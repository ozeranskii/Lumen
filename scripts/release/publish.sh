#!/usr/bin/env bash
# Writes SHA-256 checksums of the release assets, attaches the assets, the checksums and
# the update feed (appcast.sh) to an existing GitHub release, adds download and verification instructions to its notes,
# once, and publishes the release.
#
# Usage: scripts/release/publish.sh <tag> <dist directory>
# Environment: GH_TOKEN and GH_REPO for the GitHub CLI.
set -euo pipefail

tag="${1:?usage: publish.sh <tag> <dist directory>}"
dist="${2:?usage: publish.sh <tag> <dist directory>}"
: "${GH_TOKEN:?}" "${GH_REPO:?}"
version="${tag#v}"
marker="## Verifying the download"

# Releases are immutable once published, so the assets go onto the draft that
# release-please creates, and the release is published only after they're all there.
[ "$(gh release view "$tag" --json isDraft --jq .isDraft)" = true ] ||
    { echo "$tag is already published; an immutable release can't take new assets. Release a new version instead." >&2; exit 1; }

shopt -s nullglob
files=("$dist"/*.dmg "$dist"/*.zip)
[ "${#files[@]}" -gt 0 ] || { echo "$dist holds no disk image or archive to publish." >&2; exit 1; }

# The checksums are written here, from the files as they're uploaded: stapling the
# notarization ticket changes the disk image after package.sh made it.
(cd "$dist" && shasum --algorithm 256 -- "${files[@]##*/}" >SHA256SUMS && cat SHA256SUMS)
assets=("${files[@]}" "$dist"/SHA256SUMS)
# The update feed isn't a download for people, so it has no checksum; Sparkle checks its
# EdDSA signature instead.
[ -f "$dist/appcast.xml" ] && assets+=("$dist/appcast.xml")
# --clobber lets a rebuild replace the assets of the same release.
gh release upload "$tag" "${assets[@]}" --clobber

notes="$(gh release view "$tag" --json body --jq .body)"
if ! grep -qF "$marker" <<<"$notes"; then
    cat >"$dist/notes.md" <<NOTES
$notes

## Download

**Lumen-$version.dmg** is signed with Developer ID and notarized by Apple. Open it and drag Lumen to Applications.

$marker

\`\`\`sh
shasum --algorithm 256 --check SHA256SUMS --ignore-missing
gh attestation verify Lumen-$version.dmg --repo $GH_REPO
spctl --assess --type open --context context:primary-signature --verbose=2 Lumen-$version.dmg
\`\`\`
NOTES
    gh release edit "$tag" --notes-file "$dist/notes.md"
fi

gh release edit "$tag" --draft=false
echo "Published $tag."
