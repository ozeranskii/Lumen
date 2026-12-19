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
   6. creates a [build provenance attestation](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations) for the disk image and the symbols;
   7. writes `SHA256SUMS` from the final files, since stapling changes the disk image, uploads the assets, adds download and verification notes, and publishes the release (`publish.sh`);
   8. deletes the keychain and the generated signing settings, even when an earlier step failed.

If the job fails, the release stays a draft that only maintainers see. Fix the cause, then run **Signed release** from the Actions tab on `main` and enter the tag; it replaces any assets on the draft and publishes it. A published release can't be rebuilt: release a new version instead.

While `DEVELOPER_ID_ENABLED` isn't `true`, the signing job is skipped, and the Release workflow adds notes on building from source and publishes the release itself.

## One-time setup

### 1. Certificates, identifiers, and profiles

In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources):

1. **Certificate:** create a **Developer ID Application** certificate. Only the Account Holder can create it. Export it from Keychain Access as a `.p12` file with a strong password.
2. **Identifiers:** register an explicit App ID for each bundle: `dev.ozeranskii.Lumen` (the app), `dev.ozeranskii.Lumen.Setup` (the MatterSupport extension) and `dev.ozeranskii.Lumen.Widgets` (the widget extension), plus one for each extension added later. If you set your own `LUMEN_BUNDLE_ID`, use it as the prefix.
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
| `APPLE_TEAM_ID` | variable | `release` environment | the team ID |
| `LUMEN_BUNDLE_ID` | variable | `release` environment | optional; only for a fork with its own identifier |
| `DEVELOPER_ID_ENABLED` | variable | repository | `true` turns signing on |

`DEVELOPER_ID_ENABLED` is a repository variable because the workflow reads it before a job enters the environment. Each profile names its bundle identifier, so an added extension needs only its profile in the zip; the workflow doesn't change. Delete the local `.p12`, `.p8`, and zip once they're stored.

### 3. Environment protection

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
- **Xcode:** releases are built with the newest stable Xcode, the same as CI's **Release build** job: update `runs-on` and `DEVELOPER_DIR` in `sign-release.yml` and in that job together. CI's **App build** job keeps the oldest supported Xcode, 26.2, which the README names.

## Future steps

These are deliberately not set up yet:

- **Sparkle updates.** Integrating [Sparkle](https://sparkle-project.org/documentation/) would add an EdDSA key pair, the public key in `Info.plist`, and an `appcast.xml` that this workflow generates and publishes.
- **Homebrew cask.** Homebrew accepts only signed, notarized apps ([Acceptable Casks](https://docs.brew.sh/Acceptable-Casks)). With signed releases in place, a cask can be submitted and bumped automatically.
