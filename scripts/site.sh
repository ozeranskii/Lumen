#!/usr/bin/env bash
# Writes Lumen's website, https://lumen.ozeranskii.dev, to a directory: the page in site/,
# the README's screenshots from docs/images as AVIF, and the download of the latest
# release. `just docs --site` puts LumenKit's documentation alongside it, under
# documentation/.
#
# The download links to the latest release's disk image and names its version and size,
# read with gh; without gh or a release, it links to the latest release's page instead.
# The Release workflow publishes the website again after each release for that reason.
#
# Usage: scripts/site.sh <directory>
set -euo pipefail

out="${1:?usage: site.sh <directory>}"
root=$(cd "$(dirname "$0")/.." && pwd)
repository=ozeranskii/Lumen

mkdir -p "$out"
cp -R "$root/site/." "$out/"

# The screenshots, as AVIF for the page and PNG for browsers without AVIF.
for image in "$root"/docs/images/*.png; do
    name=$(basename "$image" .png)
    cp "$image" "$out/assets/$name.png"
    sips -s format avif -s formatOptions 60 "$image" --out "$out/assets/$name.avif" >/dev/null
done

# The bulb of the app's icon, which the page's light is drawn with.
cp "$root/App/AppIcon.icon/Assets/bulb.png" "$out/assets/bulb.png"

# The minimum macOS version comes from the project, like the app's.
macos=$(sed -n 's/^ *macOS: "\(.*\)"$/\1/p' "$root/project.yml" | head -1)
[[ -n "$macos" ]] || { echo "project.yml names no macOS deployment target." >&2; exit 1; }

download="https://github.com/$repository/releases/latest"
version=""
size=""
if release=$(gh release view --repo "$repository" --json tagName,assets 2>/dev/null); then
    version=$(jq -r '.tagName | ltrimstr("v")' <<<"$release")
    asset=$(jq -c --arg name "Lumen-$version.dmg" '.assets[] | select(.name == $name)' <<<"$release")
    if [[ -n "$asset" ]]; then
        download=$(jq -r .url <<<"$asset")
        size=$(jq -r '.size / 1048576 | . * 10 | round / 10 | tostring + " MB"' <<<"$asset")
    else
        version=""
    fi
fi
[[ -n "$version" ]] || echo "No disk image in the latest release; the download links to the release page." >&2

# A preview image for links, cut from the overview screenshot at the size Open Graph uses.
sips -Z 1200 "$root/docs/images/hero.png" --out "$out/assets/og.png" >/dev/null
sips -c 630 1200 "$out/assets/og.png" --out "$out/assets/og.png" >/dev/null
sips -s format jpeg -s formatOptions 82 "$out/assets/og.png" --out "$out/assets/og.jpg" >/dev/null
rm "$out/assets/og.png"

# Fill in the placeholders in every text file. Without a release, the page leaves out the
# elements marked data-release and the lines that name the version or its size.
date=$(date -u +%Y-%m-%d)
expires=$(date -u -v+11m +%Y-%m-%dT00:00:00Z 2>/dev/null || date -u -d "+11 months" +%Y-%m-%dT00:00:00Z)
# Only the files from site/: the documentation beside them is DocC's own.
(cd "$root/site" && find . -type f \( -name "*.html" -o -name "*.xml" -o -name "*.txt" \) -print0) |
    while IFS= read -r -d "" file; do
        python3 - "$out/$file" "$download" "$version" "$size" "$macos" "$date" "$expires" <<'PY'
import pathlib, re, sys

file, download, version, size, macos, date, expires = sys.argv[1:]
path = pathlib.Path(file)
text = path.read_text()
if not version:
    text = re.sub(r"<(\w+)[^>]*\bdata-release\b[^>]*>.*?</\1>", "", text, flags=re.S)
    text = "".join(line for line in text.splitlines(keepends=True)
                   if "{{VERSION}}" not in line and "{{SIZE}}" not in line)
# The Russian page writes the size the Russian way, as the app does: 8,9 МБ.
if '<html lang="ru">' in text:
    size = size.replace(".", ",").replace(" MB", "\u00a0МБ")
values = {"DOWNLOAD_URL": download, "VERSION": version, "SIZE": size, "MACOS": macos,
          "DATE": date, "EXPIRES": expires}
for key, value in values.items():
    text = text.replace("{{" + key + "}}", value)
if "{{" in text and file.endswith(".html"):
    sys.exit(f"{file} has a placeholder this script doesn't fill.")
path.write_text(text)
PY
    done
