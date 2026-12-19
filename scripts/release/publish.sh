#!/usr/bin/env bash
# Attaches the release assets to an existing GitHub release and adds download and
# verification instructions to its notes, once.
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
assets=("$dist"/*.dmg "$dist"/*.zip "$dist"/SHA256SUMS)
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
