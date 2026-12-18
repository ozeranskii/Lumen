#!/usr/bin/env bash
# Unregisters the apps of a build and their app extensions from Launch Services and
# PlugInKit, which register them when Xcode builds or launches them. Test builds then
# don't appear beside the installed Lumen, as in the widget gallery.
#
# Usage: scripts/unregister-build.sh <Build/Products/Debug directory>
set -euo pipefail

products="${1:?usage: unregister-build.sh <Build/Products/Debug directory>}"
lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# Best effort: a build that never happened, or one already unregistered, is no failure.
for extension in "$products"/*.app/Contents/PlugIns/*.appex; do
    [[ -d "$extension" ]] && { pluginkit -r "$extension" 2>/dev/null || true; }
done
for app in "$products"/*.app; do
    [[ -d "$app" ]] && { "$lsregister" -u "$app" 2>/dev/null || true; }
done
exit 0
