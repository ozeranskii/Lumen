#!/usr/bin/env bash
# Prepares a macOS runner to sign Lumen with Developer ID, following GitHub's "Installing an
# Apple certificate on macOS runners for Xcode development":
#   - imports the Developer ID Application certificate into a temporary keychain;
#   - installs every Developer ID provisioning profile from one archive, so an added
#     extension needs only its profile in that archive, not a workflow change;
#   - writes Config/Signing.local.xcconfig and an export options plist that name each
#     bundle's profile.
#
# Environment:
#   APPLE_TEAM_ID                  the team that owns the certificate and profiles
#   DEVELOPER_ID_CERTIFICATE_P12   base64 of the exported .p12
#   DEVELOPER_ID_CERTIFICATE_PASSWORD
#   DEVELOPER_ID_PROFILES          base64 of a zip that holds the .provisionprofile files
#   LUMEN_BUNDLE_ID                optional; overrides the identifier in Config/Base.xcconfig
#   SOURCE_DIR                     optional; the checkout to sign, if not this script's own
#   RUNNER_TEMP                    scratch directory, removed with the runner
#
# Writes RELEASE_KEYCHAIN and EXPORT_OPTIONS to $GITHUB_ENV when it is set.
set -euo pipefail

: "${APPLE_TEAM_ID:?}" "${DEVELOPER_ID_CERTIFICATE_P12:?}" "${DEVELOPER_ID_CERTIFICATE_PASSWORD:?}"
: "${DEVELOPER_ID_PROFILES:?}" "${RUNNER_TEMP:?}"

tooling="$(cd "$(dirname "$0")/../.." && pwd)"
source_dir="${SOURCE_DIR:-$tooling}"
keychain="$RUNNER_TEMP/release-signing.keychain-db"
export_options="$RUNNER_TEMP/ExportOptions.plist"
profiles_dir="$RUNNER_TEMP/profiles"
xcconfig="$source_dir/Config/Signing.local.xcconfig"
# Xcode 16 and later read profiles from here; earlier versions used ~/Library/MobileDevice.
installed_profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

# The keychain only lives as long as the job, so its password is random and never stored.
keychain_password="$(openssl rand -base64 32)"
[ -n "${GITHUB_ACTIONS:-}" ] && echo "::add-mask::$keychain_password"

base64 --decode <<<"$DEVELOPER_ID_CERTIFICATE_P12" >"$RUNNER_TEMP/developer-id.p12"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$RUNNER_TEMP/developer-id.p12" -P "$DEVELOPER_ID_CERTIFICATE_PASSWORD" \
    -A -t cert -f pkcs12 -k "$keychain"
rm -f "$RUNNER_TEMP/developer-id.p12"
security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"

identities="$(security find-identity -v -p codesigning "$keychain")"
grep -q "Developer ID Application: .*($APPLE_TEAM_ID)" <<<"$identities" ||
    { echo "The certificate isn't a Developer ID Application certificate of team $APPLE_TEAM_ID." >&2; exit 1; }

mkdir -p "$profiles_dir" "$installed_profiles"
base64 --decode <<<"$DEVELOPER_ID_PROFILES" >"$RUNNER_TEMP/profiles.zip"
ditto -x -k "$RUNNER_TEMP/profiles.zip" "$profiles_dir"
rm -f "$RUNNER_TEMP/profiles.zip"

cp "$tooling/Config/ExportOptions.plist" "$export_options"
/usr/libexec/PlistBuddy -c "Add :teamID string $APPLE_TEAM_ID" -c "Add :provisioningProfiles dict" "$export_options"

{
    echo "// Written by scripts/release/install-signing.sh for a Developer ID release build."
    echo "DEVELOPMENT_TEAM = $APPLE_TEAM_ID"
    echo "CODE_SIGN_IDENTITY = Developer ID Application"
    [ -n "${LUMEN_BUNDLE_ID:-}" ] && echo "LUMEN_BUNDLE_ID = $LUMEN_BUNDLE_ID"
} >"$xcconfig"

count=0
while IFS= read -r -d '' profile; do
    plist="$RUNNER_TEMP/profile.plist"
    security cms -D -i "$profile" -o "$plist"
    value() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist" 2>/dev/null; }
    name="$(value Name)"
    uuid="$(value UUID)"
    team="$(value TeamIdentifier:0)"
    app_id="$(value Entitlements:com.apple.application-identifier)"
    [ "$team" = "$APPLE_TEAM_ID" ] ||
        { echo "Profile \"$name\" belongs to team $team, not $APPLE_TEAM_ID." >&2; exit 1; }
    # Developer ID profiles aren't tied to devices.
    [ "$(value ProvisionsAllDevices)" = "true" ] ||
        { echo "Profile \"$name\" isn't a Developer ID profile." >&2; exit 1; }
    bundle_id="${app_id#"$team".}"
    cp "$profile" "$installed_profiles/$uuid.provisionprofile"
    /usr/libexec/PlistBuddy -c "Add :provisioningProfiles:$bundle_id string $name" "$export_options"
    # Each target finds its profile through its bundle identifier, which the build setting
    # operator :c99extidentifier turns into a valid setting name, as in the line below.
    echo "LUMEN_PROFILE_$(tr -c 'A-Za-z0-9_\n' '_' <<<"$bundle_id") = $name" >>"$xcconfig"
    echo "Installed profile \"$name\" for $bundle_id."
    count=$((count + 1))
done < <(find "$profiles_dir" -name '*.provisionprofile' -print0)
rm -rf "$profiles_dir" "$RUNNER_TEMP/profile.plist"

[ "$count" -gt 0 ] || { echo "The profiles archive holds no .provisionprofile files." >&2; exit 1; }
# A build setting reference for Xcode, not for the shell.
# shellcheck disable=SC2016
echo 'PROVISIONING_PROFILE_SPECIFIER = $(LUMEN_PROFILE_$(PRODUCT_BUNDLE_IDENTIFIER:c99extidentifier))' >>"$xcconfig"

if [ -n "${GITHUB_ENV:-}" ]; then
    echo "RELEASE_KEYCHAIN=$keychain" >>"$GITHUB_ENV"
    echo "EXPORT_OPTIONS=$export_options" >>"$GITHUB_ENV"
fi
