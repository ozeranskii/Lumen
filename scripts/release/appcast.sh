#!/usr/bin/env bash
# Writes appcast.xml, the feed through which Sparkle updates Lumen, for a notarized and
# stapled disk image: the previous release's feed with an item for this one, signed with
# the EdDSA key, as Sparkle's generate_appcast does it
# (https://sparkle-project.org/documentation/publishing/).
#
# The item's download is the disk image on this release, and its notes are the release's
# notes. Each release uploads its own appcast.xml, and the app reads the latest release's
# copy, so the feed and the updates stay on GitHub with the release.
#
# A tag from before Lumen had Sparkle has no tools to build an item with; its release
# carries the previous feed over unchanged, because installed copies read the latest
# release's feed.
#
# Usage: scripts/release/appcast.sh <tag> <dist directory>
# Environment:
#   SPARKLE_PRIVATE_KEY the EdDSA private key that generate_keys -x exported (RELEASING.md)
#   SOURCE_DIR          optional; the checkout that was built, whose Vendor/Sparkle has the tools
#   GH_TOKEN, GH_REPO   for the GitHub CLI
# Writes <dist>/appcast.xml.
set -euo pipefail

tag="${1:?usage: appcast.sh <tag> <dist directory>}"
dist="${2:?usage: appcast.sh <tag> <dist directory>}"
: "${GH_TOKEN:?}" "${GH_REPO:?}"
version="${tag#v}"
source_dir="${SOURCE_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
tools="$source_dir/Vendor/Sparkle/bin"
image="$dist/Lumen-$version.dmg"

[ -f "$image" ] || { echo "$image doesn't exist." >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
feed="$work/feed"
mkdir "$feed"

# The latest published release's feed holds the earlier items; the first release with
# Sparkle starts a new one. generate_appcast keeps the three newest.
if gh release download --pattern appcast.xml --dir "$feed" 2>"$work/download.log"; then
    echo "Adding $tag to the feed of $(gh release view --json tagName --jq .tagName)."
elif grep -qiE "no assets to download|no assets match the file pattern|release not found" "$work/download.log"; then
    echo "No earlier release has a feed; starting one."
else
    cat "$work/download.log" >&2
    exit 1
fi

if [ ! -f "$source_dir/scripts/sparkle.sh" ]; then
    echo "$tag predates Sparkle, so its app doesn't update itself; its release keeps the previous feed."
    [ ! -f "$feed/appcast.xml" ] || cp "$feed/appcast.xml" "$dist/appcast.xml"
    exit 0
fi
: "${SPARKLE_PRIVATE_KEY:?}"
[ -x "$tools/generate_appcast" ] ||
    { echo "$tools has no generate_appcast; the build runs scripts/sparkle.sh, which builds it." >&2; exit 1; }

cp "$image" "$feed/"
# Sparkle shows these notes in its update window; it renders Markdown (2.9 and later).
gh release view "$tag" --json body --jq .body >"$feed/Lumen-$version.md"

# The key goes through standard input, as generate_appcast recommends for secrets.
printenv SPARKLE_PRIVATE_KEY | "$tools/generate_appcast" \
    --ed-key-file - \
    --download-url-prefix "https://github.com/$GH_REPO/releases/download/$tag/" \
    --embed-release-notes \
    --full-release-notes-url "https://github.com/$GH_REPO/releases" \
    --link "https://github.com/$GH_REPO" \
    --maximum-deltas 0 \
    "$feed"

# The feed must name this release, its signed disk image and the app's bundle identifier,
# or Lumen ignores it (SURequireFeedBundleIdentifier).
appcast="$feed/appcast.xml"
grep -qF "<sparkle:shortVersionString>$version</sparkle:shortVersionString>" "$appcast" ||
    { echo "The feed has no item for $version." >&2; exit 1; }
# generate_appcast signs an item only if the key matches the app's SUPublicEDKey.
enclosure="$(grep -F "url=\"https://github.com/$GH_REPO/releases/download/$tag/Lumen-$version.dmg\"" "$appcast" || true)"
[[ "$enclosure" == *"sparkle:edSignature="* ]] ||
    { echo "The feed has no signed item for this release's disk image; is the key the one whose public half the app has?" >&2; exit 1; }
grep -q "<sparkle:bundleIdentifier>" "$appcast" ||
    { echo "The feed doesn't name the app's bundle identifier." >&2; exit 1; }
printenv SPARKLE_PRIVATE_KEY | "$tools/sign_update" --ed-key-file - --verify "$appcast"
cp "$appcast" "$dist/appcast.xml"
echo "Wrote $dist/appcast.xml."
