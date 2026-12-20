#!/usr/bin/env bash
# Builds Sparkle, the framework that updates Lumen outside the Mac App Store, from source
# and puts it in Vendor/Sparkle, which project.yml embeds. XcodeGen runs this script before
# it generates the project, so every build has it.
#
# Sparkle's prebuilt framework has no arm64e slice, and an arm64e process, such as Lumen's
# Release build with pointer authentication, can't load a framework without one. Sparkle
# supports building it with arm64e from source (ARCHS in its ConfigCommon.xcconfig), which
# is what this script does, from a tag pinned to its commit.
#
# Writes Vendor/Sparkle/Sparkle.framework and the tools that sign updates and write the
# appcast, Vendor/Sparkle/bin/{generate_appcast,generate_keys,sign_update}. A build is
# reused while the version, the commit and Xcode stay the same.
#
# To update Sparkle, set version and commit to a new release from
# https://github.com/sparkle-project/Sparkle/releases, then check its upgrade notes:
# https://sparkle-project.org/documentation/upgrading/
set -euo pipefail

version=2.11.0
commit=bef2743ccad93e1c04e70c44cd80252d90d2637f

root="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$root/Vendor/Sparkle"
xcode="$(xcodebuild -version | tr '\n' ' ')"
stamp="Sparkle $version ($commit), $xcode"
if [ -f "$vendor/.stamp" ] && [ "$(cat "$vendor/.stamp")" = "$stamp" ]; then
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
echo "Building Sparkle $version from source with arm64e…"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$version" \
    https://github.com/sparkle-project/Sparkle.git "$work/source"
actual="$(git -C "$work/source" rev-parse HEAD)"
[ "$actual" = "$commit" ] ||
    { echo "Sparkle's tag $version is at $actual, not the pinned $commit." >&2; exit 1; }

build() {
    xcodebuild build -project "$work/source/Sparkle.xcodeproj" -scheme "$1" -configuration Release \
        -derivedDataPath "$work/build" -quiet "${@:2}"
}
# The framework loads into Lumen, so it has every slice Lumen has. The tools run on the
# build machine only; Sparkle doesn't build them for arm64e yet.
build Sparkle ARCHS="arm64 arm64e x86_64" ONLY_ACTIVE_ARCH=NO
for tool in generate_appcast generate_keys sign_update; do
    build "$tool"
done

products="$work/build/Build/Products/Release"
rm -rf "$vendor"
mkdir -p "$vendor/bin"
ditto "$products/Sparkle.framework" "$vendor/Sparkle.framework"
for tool in generate_appcast generate_keys sign_update; do
    cp "$products/$tool" "$vendor/bin/"
done
cp "$work/source/LICENSE" "$vendor/LICENSE"
echo "$stamp" >"$vendor/.stamp"
echo "Built Sparkle $version: $(lipo -archs "$vendor/Sparkle.framework/Versions/B/Sparkle")."
