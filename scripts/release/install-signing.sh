#!/usr/bin/env bash
# Prepares a macOS runner to sign Lumen for one distribution channel, following GitHub's
# "Installing an Apple certificate on macOS runners for Xcode development":
#   - imports the channel's certificates into a temporary keychain;
#   - installs every provisioning profile from one archive, after checking that each is
#     the channel's kind, so an added extension needs only its profile in that archive,
#     not a workflow change;
#   - writes Config/Signing.local.xcconfig and an export options plist that name each
#     bundle's profile.
#
# Usage: scripts/release/install-signing.sh [developer-id | app-store]
#   developer-id (the default) signs for direct download, app-store for the Mac App Store.
# Environment:
#   APPLE_TEAM_ID                  the team that owns the certificates and profiles
#   LUMEN_BUNDLE_ID                optional; overrides the identifier in Config/Base.xcconfig
#   SOURCE_DIR                     optional; the checkout to sign, if not this script's own
#   RUNNER_TEMP                    scratch directory, removed with the runner
# For developer-id:
#   DEVELOPER_ID_CERTIFICATE_P12   base64 of the exported Developer ID Application .p12
#   DEVELOPER_ID_CERTIFICATE_PASSWORD
#   DEVELOPER_ID_PROFILES          base64 of a zip that holds the Developer ID .provisionprofile files
# For app-store:
#   APPLE_DISTRIBUTION_CERTIFICATE_P12  base64 of the exported Apple Distribution .p12
#   APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD
#   MAC_INSTALLER_CERTIFICATE_P12       base64 of the exported Mac Installer Distribution .p12
#   MAC_INSTALLER_CERTIFICATE_PASSWORD
#   MAC_APP_STORE_PROFILES              base64 of a zip that holds the Mac App Store .provisionprofile files
#
# Writes RELEASE_KEYCHAIN and EXPORT_OPTIONS to $GITHUB_ENV when it is set.
set -euo pipefail

method="${1:-developer-id}"
: "${APPLE_TEAM_ID:?}" "${RUNNER_TEMP:?}"
case "$method" in
    developer-id)
        : "${DEVELOPER_ID_CERTIFICATE_P12:?}" "${DEVELOPER_ID_CERTIFICATE_PASSWORD:?}" "${DEVELOPER_ID_PROFILES:?}"
        template=ExportOptions.plist
        identity="Developer ID Application"
        profiles="$DEVELOPER_ID_PROFILES"
        ;;
    app-store)
        : "${APPLE_DISTRIBUTION_CERTIFICATE_P12:?}" "${APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD:?}"
        : "${MAC_INSTALLER_CERTIFICATE_P12:?}" "${MAC_INSTALLER_CERTIFICATE_PASSWORD:?}" "${MAC_APP_STORE_PROFILES:?}"
        template=ExportOptions-AppStore.plist
        identity="Apple Distribution"
        profiles="$MAC_APP_STORE_PROFILES"
        ;;
    *)
        echo "usage: install-signing.sh [developer-id | app-store]" >&2
        exit 1
        ;;
esac

tooling="$(cd "$(dirname "$0")/../.." && pwd)"
source_dir="${SOURCE_DIR:-$tooling}"
keychain="$RUNNER_TEMP/release-signing.keychain-db"
export_options="$RUNNER_TEMP/ExportOptions-$method.plist"
profiles_dir="$RUNNER_TEMP/profiles"
xcconfig="$source_dir/Config/Signing.local.xcconfig"
# Xcode 16 and later read profiles from here; earlier versions used ~/Library/MobileDevice.
installed_profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

# The keychain only lives as long as the job, so its password is random and never stored.
keychain_password="$(openssl rand -base64 32)"
[ -n "${GITHUB_ACTIONS:-}" ] && echo "::add-mask::$keychain_password"

security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"

# Imports a base64 .p12, given with its password, into the keychain.
import_certificate() {
    base64 --decode <<<"$1" >"$RUNNER_TEMP/certificate.p12"
    security import "$RUNNER_TEMP/certificate.p12" -P "$2" -A -t cert -f pkcs12 -k "$keychain"
    rm -f "$RUNNER_TEMP/certificate.p12"
}
if [ "$method" = developer-id ]; then
    import_certificate "$DEVELOPER_ID_CERTIFICATE_P12" "$DEVELOPER_ID_CERTIFICATE_PASSWORD"
else
    # Apple Distribution signs the app and its extensions; the installer package that the
    # Mac App Store takes must be signed with a Mac Installer Distribution certificate,
    # which Apple Distribution can't replace.
    import_certificate "$APPLE_DISTRIBUTION_CERTIFICATE_P12" "$APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD"
    import_certificate "$MAC_INSTALLER_CERTIFICATE_P12" "$MAC_INSTALLER_CERTIFICATE_PASSWORD"
fi
security set-key-partition-list -S apple-tool:,apple: -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"

identities="$(security find-identity -v -p codesigning "$keychain")"
grep -q "\"$identity: .*($APPLE_TEAM_ID)\"" <<<"$identities" ||
    { echo "The keychain has no $identity certificate of team $APPLE_TEAM_ID." >&2; exit 1; }
installer=""
if [ "$method" = app-store ]; then
    # Installer certificates don't sign code, so only the default (basic) policy lists
    # them. Their common name starts with "3rd Party Mac Developer Installer" or, for
    # newer ones, "Mac Installer Distribution". xcodebuild's "Mac Installer Distribution"
    # selector doesn't find the older name, so the export options name the certificate by
    # its SHA-1 hash instead.
    installer="$(security find-identity -v "$keychain" |
        grep -E "\"(3rd Party Mac Developer Installer|Mac Installer Distribution): .*\($APPLE_TEAM_ID\)\"" |
        awk 'NR == 1 { print $2 }')"
    [ -n "$installer" ] ||
        { echo "The keychain has no Mac Installer Distribution certificate of team $APPLE_TEAM_ID." >&2; exit 1; }
fi

mkdir -p "$profiles_dir" "$installed_profiles"
base64 --decode <<<"$profiles" >"$RUNNER_TEMP/profiles.zip"
ditto -x -k "$RUNNER_TEMP/profiles.zip" "$profiles_dir"
rm -f "$RUNNER_TEMP/profiles.zip"

cp "$tooling/Config/$template" "$export_options"
/usr/libexec/PlistBuddy -c "Add :teamID string $APPLE_TEAM_ID" -c "Add :provisioningProfiles dict" "$export_options"
[ -z "$installer" ] || /usr/libexec/PlistBuddy -c "Set :installerSigningCertificate $installer" "$export_options"

{
    echo "// Written by scripts/release/install-signing.sh for a $method release build."
    echo "DEVELOPMENT_TEAM = $APPLE_TEAM_ID"
    echo "CODE_SIGN_IDENTITY = $identity"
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
    # A profile's kind shows in its devices: a Developer ID profile runs on every Mac
    # (ProvisionsAllDevices), a development profile lists its Macs (ProvisionedDevices),
    # and a Mac App Store profile has neither.
    all_devices="$(value ProvisionsAllDevices || true)"
    if [ "$method" = developer-id ]; then
        [ "$all_devices" = true ] ||
            { echo "Profile \"$name\" isn't a Developer ID profile." >&2; exit 1; }
    elif [ -n "$all_devices" ] || value ProvisionedDevices >/dev/null; then
        echo "Profile \"$name\" isn't a Mac App Store profile." >&2
        exit 1
    fi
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
