# Releasing Lumen

<!-- "Developer ID Application" is the name of Apple's certificate type. -->
<!-- vale Google.WordListCase["Application"] = NO -->

Releases are cut by [release-please](https://github.com/googleapis/release-please): merging its pull request tags the version and creates a GitHub release with the changelog. Without more setup, a release contains source code only.

The repository's releases are [immutable](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases): once published, a release's assets and tag can't change. So release-please creates each release as a **draft**, with its tag created right away (`draft` and `force-tag-creation` in `release-please-config.json`), and the release is published only after its assets are attached, as GitHub recommends.

Once Developer ID signing is set up, the same release also carries a signed, notarized disk image built by GitHub Actions. This page is the one-time setup for that, the release flow, and the upkeep. It assumes a paid [Apple Developer Program](https://developer.apple.com/programs/) membership; a free Personal Team can't create Developer ID certificates.

## How a release flows

1. Merging the release pull request runs the **Release** workflow (`.github/workflows/release.yml`). release-please tags `vX.Y.Z` and creates the release as a draft.
2. If the repository variable `DEVELOPER_ID_ENABLED` is `true`, the workflow's **Signed release** job calls `.github/workflows/sign-release.yml`. It's a job in the same workflow because a release that `GITHUB_TOKEN` publishes doesn't start other workflows ([GitHub docs](https://docs.github.com/en/actions/concepts/security/github_token)).
3. That job runs in the `release` environment, the only place the signing secrets exist. On an `xcode-27` runner, with the newest stable Xcode, it:
   1. checks out the release scripts at the running commit and the app's source at the tag;
   2. imports the Developer ID Application certificate into a temporary keychain with a random password, and installs the provisioning profiles (`scripts/release/install-signing.sh`);
   3. archives the Release configuration, exports it for Developer ID, and verifies the signature, the hardened runtime, and the absence of `get-task-allow` in every bundle (`build.sh`). The build number (`CFBundleVersion`) is the number of commits up to the tag, so it grows with every release, as the App Store requires; the version (`CFBundleShortVersionString`) is the tag's;
   4. builds a signed `Lumen-X.Y.Z.dmg` and zips the debug symbols (`package.sh`);
   5. notarizes the disk image with an App Store Connect API key, staples the ticket, and checks it with Gatekeeper (`notarize.sh`);
   6. writes `appcast.xml`, the feed through which the app updates itself with [Sparkle](https://sparkle-project.org): the previous release's feed plus an item for this disk image, with the release's notes, signed with the EdDSA update key (`appcast.sh`);
   7. creates a [build provenance attestation](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations) for the disk image and the symbols;
   8. writes `SHA256SUMS` from the final files, since stapling changes the disk image, uploads the assets and the feed, adds download and verification notes, and publishes the release (`publish.sh`);
   9. deletes the keychain and the generated signing settings, even when an earlier step failed.

4. The workflow's **Website** job then publishes [Lumen's website](https://lumen.ozeranskii.dev) again (`.github/workflows/website.yml`), so its download is the new disk image.

If the job fails, the release stays a draft that only maintainers see. Fix the cause, then run **Signed release** from the Actions tab on `main` and enter the tag; it replaces any assets on the draft and publishes it. A published release can't be rebuilt: release a new version instead.

While `DEVELOPER_ID_ENABLED` isn't `true`, the signing job is skipped, and the Release workflow adds notes on building from source and publishes the release itself.

## One-time setup

### 1. Certificates, identifiers, and profiles

In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources):

1. **Certificate:** create a **Developer ID Application** certificate. Only the Account Holder can create it. Export it from Keychain Access as a `.p12` file with a strong password.
2. **Identifiers:** register an explicit App ID for each bundle: `dev.ozeranskii.Lumen` (the app), `dev.ozeranskii.Lumen.Setup` (the MatterSupport extension) and `dev.ozeranskii.Lumen.Widgets` (the widget extension), plus one for each extension added later. If you set your own `LUMEN_BUNDLE_ID`, use it as the prefix. On each App ID, turn on the **Enhanced Security** capability, which Lumen's entitlements use (`project.yml`): Xcode refuses to archive with a profile that lacks it (it reports that the profile "doesn't include the Enhanced Security capability"). A profile records the App ID's capabilities when it's made, so regenerate every profile after changing them.
3. **App Group:** Lumen uses the macOS team-prefixed form, `<TeamID>.dev.ozeranskii.Lumen`, which needs no registration. The keychain access group, `<TeamID>.dev.ozeranskii.Lumen`, is covered by each App ID's team prefix.
4. **Profiles:** for each App ID, create a **Developer ID** provisioning profile (macOS, Distribution) that uses the certificate from step 1. Give each one a clear name and download it.
5. **API key:** in [App Store Connect → Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), create a **Team** key for `notarytool` and download the `.p8` file; it can be downloaded only once. Give it the least role that notarization accepts; Developer is the usual choice. Note the key ID and the issuer ID.

### 2. GitHub secrets and variables

The signing secrets belong to the `release` environment, never to the repository, so a workflow can read them only from a job that the environment allows. With the GitHub CLI:

```sh
base64 -i DeveloperID.p12 | gh secret set DEVELOPER_ID_CERTIFICATE_P12 --env release
gh secret set DEVELOPER_ID_CERTIFICATE_PASSWORD --env release
ditto -c -k --sequesterRsrc profiles profiles.zip   # a folder with every .provisionprofile
base64 -i profiles.zip | gh secret set DEVELOPER_ID_PROFILES --env release
base64 -i AuthKey_ABC123DEFG.p8 | gh secret set APP_STORE_CONNECT_API_KEY --env release
gh secret set APP_STORE_CONNECT_API_KEY_ID --env release
gh secret set APP_STORE_CONNECT_ISSUER_ID --env release
gh variable set APPLE_TEAM_ID --env release
gh variable set DEVELOPER_ID_ENABLED --body true
```

| Name | Kind | Where | Value |
|---|---|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12` | secret | `release` environment | base64 of the `.p12` |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | secret | `release` environment | the `.p12` password |
| `DEVELOPER_ID_PROFILES` | secret | `release` environment | base64 of a zip of every Developer ID `.provisionprofile` |
| `APP_STORE_CONNECT_API_KEY` | secret | `release` environment | base64 of `AuthKey_<ID>.p8` |
| `APP_STORE_CONNECT_API_KEY_ID` | secret | `release` environment | the key ID |
| `APP_STORE_CONNECT_ISSUER_ID` | secret | `release` environment | the issuer ID |
| `SPARKLE_PRIVATE_KEY` | secret | `release` environment | the EdDSA update key, as `generate_keys -x` exports it |
| `APPLE_TEAM_ID` | variable | `release` environment | the team ID |
| `LUMEN_BUNDLE_ID` | variable | `release` environment | optional; only for a fork with its own identifier |
| `DEVELOPER_ID_ENABLED` | variable | repository | `true` turns signing on |

`DEVELOPER_ID_ENABLED` is a repository variable because the workflow reads it before a job enters the environment. Each profile names its bundle identifier, so an added extension needs only its profile in the zip; the workflow doesn't change. Delete the local `.p12`, `.p8`, and zip once they're stored.

### 3. Software update key

The app checks for updates in the feed of the latest release, `https://github.com/ozeranskii/Lumen/releases/latest/download/appcast.xml`, and accepts a feed and an update only with a valid signature from one EdDSA key ([Sparkle's documentation](https://sparkle-project.org/documentation/#3-segue-for-security-concerns)). The private key signs every release, so it lives in your login keychain and in the `release` environment, nowhere else. `just generate` builds Sparkle's tools into `Vendor/Sparkle/bin`:

```sh
Vendor/Sparkle/bin/generate_keys              # creates the key in the login keychain once and prints its public half
Vendor/Sparkle/bin/generate_keys -x sparkle.key
gh secret set SPARKLE_PRIVATE_KEY --env release < sparkle.key
rm sparkle.key
```

Put the public half into `LUMEN_UPDATE_PUBLIC_KEY` in `Config/Base.xcconfig`. Keep a backup of the keychain item: an app can verify updates only with the key whose public half it has, so a lost key means people must download the next version by hand. A fork that publishes its own releases sets its own feed and key in `Signing.local.xcconfig`, or clears both, which turns updates off.

### 4. Environment protection

The `release` environment accepts deployments only from `main`, administrators can't bypass that rule, and **Required reviewers** makes every signing run wait for the maintainer's approval.

## Verifying a download

Each signed release lists these commands in its notes:

```sh
shasum --algorithm 256 --check SHA256SUMS --ignore-missing
gh attestation verify Lumen-X.Y.Z.dmg --repo ozeranskii/Lumen
spctl --assess --type open --context context:primary-signature --verbose=2 Lumen-X.Y.Z.dmg
```

The attestation proves the disk image was built by this repository's workflow from the tagged commit; `spctl` confirms that the Developer ID signature and the notarization ticket are valid.

## Upkeep

- **Membership:** renews yearly. If it lapses, new builds can't be signed or notarized; apps already released keep working.
- **Developer ID certificate:** check its expiry in Certificates, Identifiers & Profiles. Before it expires, create a new one, update `DEVELOPER_ID_CERTIFICATE_P12` and the password, regenerate the profiles with it, and update `DEVELOPER_ID_PROFILES`.
- **Profiles:** Developer ID profiles stay valid for 18 years ([Apple](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)). An app that embeds an expired profile doesn't launch, so regenerate them well before then, and whenever an App ID's capabilities change.
- **API key:** API keys don't expire. Revoke and replace the key if it may have leaked, and when the person who created it leaves.
- **Sparkle:** `scripts/sparkle.sh` pins Sparkle's version and commit, and builds it from source because the prebuilt framework has no arm64e slice. To update it, set both to a new [release](https://github.com/sparkle-project/Sparkle/releases) and read Sparkle's [upgrade notes](https://sparkle-project.org/documentation/upgrading/).
- **Update key:** it doesn't expire. If it may have leaked, generate a new one and follow Sparkle's [key rotation](https://sparkle-project.org/documentation/#rotating-signing-keys) steps, so that installed copies still accept the next update.
- **Xcode:** releases are built with the newest stable Xcode, the same as CI's **Release build** job: update `runs-on` and `DEVELOPER_DIR` in `sign-release.yml` and in that job together. CI's **App build** job keeps the oldest supported Xcode, 26.2, which the README names.

## Mac App Store

The same releases can also go to the Mac App Store. The **Mac App Store** workflow (`.github/workflows/app-store.yml`) builds a published release tag, signs it for the store, and uploads it to App Store Connect. Submitting a build for review is a deliberate step, so nothing runs it automatically: run it by hand for each release that should reach the store.

### How an App Store upload flows

1. Once a release is published with its Developer ID build, run **Mac App Store** from the Actions tab on `main` and enter the tag, such as `v1.2.0`. The repository variable `APP_STORE_ENABLED` must be `true`.
2. The job waits for approval in the `app-store` environment, the only place the Mac App Store secrets exist. On an `xcode-27` runner, with the same Xcode as the Developer ID build, it:
   1. checks that the tag has a published release, not a draft;
   2. checks out the release scripts at the running commit and the app's source at the tag;
   3. imports the Apple Distribution and Mac Installer Distribution certificates into a temporary keychain and installs the Mac App Store profiles (`install-signing.sh app-store`), rejecting any profile of another kind. The export options name the installer certificate by its SHA-1 hash, because the `Mac Installer Distribution` selector of `xcodebuild` doesn't find the older common name that the portal still gives these certificates;
   4. archives the Release configuration (`archive.sh`), the same way as the Developer ID build;
   5. exports the archive as `Lumen.pkg`, signed with the Mac Installer Distribution certificate, and verifies the package's signature, and in every bundle the Apple Distribution signature, the hardened runtime, the Enhanced Security entitlements, the absence of `get-task-allow`, the embedded profile, and the arm64e slice (`export.sh`);
   6. exports it again, the same way, straight to App Store Connect with the API key, with the debug symbols (`upload.sh`);
   7. deletes the keychain and the generated signing settings, even when an earlier step failed.
3. App Store Connect processes the build, which then appears in TestFlight. Test it there, then add it to the version's page and submit it for review.

The export keeps Lumen's own build number, the number of commits up to the tag (`manageAppVersionAndBuildNumber` is off in `Config/ExportOptions-AppStore.plist`), so the store's build matches the Developer ID build of the same release. App Store Connect accepts each build number once: a second upload of the same tag fails, so fix a rejected build with a new release. `Info.plist` declares that Lumen uses only exempt encryption, so uploads skip the export compliance question.

`archive.sh` makes one archive and `export.sh` exports it for the channel that its export options name, so the Developer ID build (`build.sh`) and the App Store build share the same steps. To check a Mac App Store package locally without uploading it, run `just export-app-store`: it archives with your team from `Config/Signing.local.xcconfig`, lets Xcode pick or create your distribution certificates and profiles, and runs the same checks on `Lumen.pkg`.

Mac App Store apps get their updates from the store only ([App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#software-requirements) 2.4.5), so the store's build leaves out Sparkle, which the Developer ID build embeds. `project.yml` defines both from one template: the `Lumen` target, with Sparkle, its Info.plist keys and its Mach service exception, and the `LumenAppStore` target, without any of them, whose code has no update controls (`#if canImport(Sparkle)` in `SoftwareUpdater.swift`). The workflow and `just export-app-store` archive `LumenAppStore` (`SCHEME` for `archive.sh`), CI builds it with every pull request (`just build --app-store`), and `export.sh` refuses a store package that includes Sparkle. A tag from before this split has no `LumenAppStore` scheme, so the store can take only releases after 2.3.0.

### One-time setup

The App Store Connect record for `dev.ozeranskii.Lumen` must exist. Then, in [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources):

1. **Certificates:** create an **Apple Distribution** certificate, which signs the app and its extensions, and a **Mac Installer Distribution** certificate, which signs the installer package that the store takes; Apple Distribution can't sign that package. Export each from Keychain Access as its own `.p12` file with a strong password. Separate files let each certificate be renewed on its own.
2. **Identifiers:** the App IDs from the Developer ID setup serve both channels. Each needs the **Enhanced Security** capability, as described there.
3. **Profiles:** for each App ID, create a **Mac App Store Connect** provisioning profile (macOS, Distribution) that uses the Apple Distribution certificate, with these names:

   | Profile name | App ID |
   |---|---|
   | `Lumen Mac App Store` | `dev.ozeranskii.Lumen` |
   | `Lumen Setup Extension Mac App Store` | `dev.ozeranskii.Lumen.Setup` |
   | `Lumen Widgets Extension Mac App Store` | `dev.ozeranskii.Lumen.Widgets` |

   `install-signing.sh` reads each profile's name and bundle identifier from the profile itself, so other names work too, but these keep the export options and the build logs readable. Name a profile for a later extension the same way.
4. **API key:** uploading a build needs a **Team** key with the Developer role or higher; the notarization key qualifies. GitHub never shows a secret again, so store the key's `.p8` file in the new environment too, or create a new key if that file is gone.

Create the `app-store` environment, and store the secrets there, never in the repository. As for `release`, it accepts deployments only from `main`, administrators can't bypass that rule, and **Required reviewers** makes every upload wait for the maintainer's approval. With the GitHub CLI:

```sh
gh api --method PUT "repos/{owner}/{repo}/environments/app-store" --input - <<JSON
{"reviewers": [{"type": "User", "id": $(gh api user --jq .id)}], "can_admins_bypass": false,
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
gh api --method POST "repos/{owner}/{repo}/environments/app-store/deployment-branch-policies" -f name=main -f type=branch

base64 -i AppleDistribution.p12 | gh secret set APPLE_DISTRIBUTION_CERTIFICATE_P12 --env app-store
gh secret set APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD --env app-store
base64 -i MacInstallerDistribution.p12 | gh secret set MAC_INSTALLER_CERTIFICATE_P12 --env app-store
gh secret set MAC_INSTALLER_CERTIFICATE_PASSWORD --env app-store
ditto -c -k --sequesterRsrc profiles profiles.zip   # a folder with the Mac App Store .provisionprofile files
base64 -i profiles.zip | gh secret set MAC_APP_STORE_PROFILES --env app-store
base64 -i AuthKey_ABC123DEFG.p8 | gh secret set APP_STORE_CONNECT_API_KEY --env app-store
gh secret set APP_STORE_CONNECT_API_KEY_ID --env app-store
gh secret set APP_STORE_CONNECT_ISSUER_ID --env app-store
gh variable set APPLE_TEAM_ID --env app-store
gh variable set APP_STORE_ENABLED --body true
```

| Name | Kind | Where | Value |
|---|---|---|---|
| `APPLE_DISTRIBUTION_CERTIFICATE_P12` | secret | `app-store` environment | base64 of the Apple Distribution `.p12` |
| `APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD` | secret | `app-store` environment | its password |
| `MAC_INSTALLER_CERTIFICATE_P12` | secret | `app-store` environment | base64 of the Mac Installer Distribution `.p12` |
| `MAC_INSTALLER_CERTIFICATE_PASSWORD` | secret | `app-store` environment | its password |
| `MAC_APP_STORE_PROFILES` | secret | `app-store` environment | base64 of a zip of every Mac App Store `.provisionprofile` |
| `APP_STORE_CONNECT_API_KEY` | secret | `app-store` environment | base64 of `AuthKey_<ID>.p8` |
| `APP_STORE_CONNECT_API_KEY_ID` | secret | `app-store` environment | the key ID |
| `APP_STORE_CONNECT_ISSUER_ID` | secret | `app-store` environment | the issuer ID |
| `APPLE_TEAM_ID` | variable | `app-store` environment | the team ID |
| `LUMEN_BUNDLE_ID` | variable | `app-store` environment | optional; only for a fork with its own identifier |
| `APP_STORE_ENABLED` | variable | repository | `true` turns the workflow on |

Delete the local `.p12` files, `.p8`, and zip once they're stored.

### Upkeep

- **Certificates:** Apple Distribution and Mac Installer Distribution certificates expire after a year. Before one expires, create a new one and update its secret and password; after a new Apple Distribution certificate, regenerate the three profiles with it and update `MAC_APP_STORE_PROFILES`.
- **Profiles:** regenerate them, and update `MAC_APP_STORE_PROFILES`, whenever an App ID's capabilities change or a profile expires; `install-signing.sh` installs whatever the zip holds.
- **Xcode:** `app-store.yml` uses the same `runs-on` and `DEVELOPER_DIR` as `sign-release.yml`; update them together.

## Future steps

These are deliberately not set up yet:

- **Homebrew cask.** Homebrew accepts only signed, notarized apps ([Acceptable Casks](https://docs.brew.sh/Acceptable-Casks)). With signed releases in place, a cask can be submitted and bumped automatically.
