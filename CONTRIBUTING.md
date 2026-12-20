# Contributing to Lumen

Thanks for your interest in Lumen. This document explains how to report problems, how the project is built and what a change needs before it can be merged.

## Before you start

Lumen is open source under the [MIT License](LICENSE), and contributions are welcome. Small fixes can go straight to a pull request. For a new feature or a larger change, open an issue first and describe what you want to change, so you don't spend time on something that doesn't fit the project.

By submitting a contribution you confirm that you wrote it or have the right to submit it, and you agree that it's licensed under the [MIT License](LICENSE), like the rest of Lumen.

Questions about using or building Lumen go to [Discussions](https://github.com/ozeranskii/Lumen/discussions); see [SUPPORT.md](SUPPORT.md).

Everyone taking part in the project follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Reporting bugs and requesting features

- **Bugs:** use the *Bug report* issue form. Include the macOS version, the Lumen version or commit, the light's model and firmware, your Thread border router and, if you can, logs (see below).
- **Features:** use the *Feature request* issue form and describe the problem before the solution.
- **Security issues:** don't open an issue; follow the [security policy](SECURITY.md).

### Collecting logs

Lumen logs to the unified logging system under the `dev.ozeranskii.Lumen` subsystem (categories `matter`, `keys`, `storage` and `light`). To capture logs while you reproduce a problem:

```sh
log stream --level debug --predicate 'subsystem == "dev.ozeranskii.Lumen"'
```

Matter.framework writes its own messages to the same log; leave the predicate out to include them. Remove setup codes, node IDs and serial numbers you don't want to share before you attach logs.

## Development setup

You need macOS 26.2 or later and Xcode 26.2 or later. The other tools, [just](https://just.systems), [XcodeGen](https://github.com/yonaskolb/XcodeGen), Vale, actionlint, zizmor, ShellCheck, typos, Periphery, lychee, oxipng, and ffmpeg, are listed in the `Brewfile`. See [Building from source](README.md#building-from-source) for the full steps, including signing with a free Personal Team.

```sh
brew install just
just setup                # brew bundle, then vale sync
cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig   # set DEVELOPMENT_TEAM
just generate
open Lumen.xcodeproj
```

The `justfile` holds every development task. Run `just` to list them by group, and `just --usage <recipe>` to see a recipe's options:

| Task | Command |
|---|---|
| Build unsigned or signed | `just build`, `just build --configuration Release --signed` |
| Build and open, optionally in demo mode | `just run`, `just run --demo --language en` |
| Install a signed Release to `~/Applications` | `just install` |
| Tests, optionally filtered | `just test`, `just test --filter Color` |
| Test coverage of LumenKit | `just test --coverage`, then `just coverage` |
| Unit tests of the app's own logic | `just test-app` |
| Accessibility audits of each screen | `just test-ui`, `just test-ui --test testSettings` |
| Format Swift | `just format` |
| Every linter, in parallel | `just lint` |
| Unused code, after a build | `just lint-unused` |
| Broken links in the documentation | `just lint-links` |
| LumenKit's documentation, in Xcode | `just docs` |
| Everything CI checks | `just check` |
| Check a translation | `just localizations ru` |
| Refresh the PAA roots | `just paa-roots` |
| Versions of Xcode and the tools | `just doctor` |

Builds go to `~/Library/Caches/Lumen/DerivedData`, and the Mac App Store variant's to `DerivedData-AppStore` beside it; set `LUMEN_DERIVED_DATA` to use another folder.

- `Lumen.xcodeproj` is generated from `project.yml` and isn't committed. Change targets, settings, entitlements, and Info.plist keys in `project.yml`, then run `xcodegen generate` again.
- `Config/Signing.local.xcconfig` holds your personal team ID and is git-ignored. Never commit it.
- Logic that doesn't need the UI belongs in `Packages/LumenKit`, where it can be tested without signing.

## Checks

Run these before you open a pull request. CI runs the same recipes, except that zizmor and Vale run through their GitHub Actions, which add annotations to the pull request and read the same configuration.

```sh
just format   # the toolchain's swift-format, configured in .swift-format
just check    # every linter, LumenKit's tests, an unsigned build, and the unused-code scan
```

`just lint` runs swift-format, actionlint and zizmor on the workflows, ShellCheck on the scripts, Vale on the documentation, `just --fmt --check` on the `justfile`, and typos on everything, all in parallel. Each also runs on its own, for example `just lint-docs`.

- **typos** checks the spelling of identifiers, comments, and strings. Add a real word it doesn't know to `_typos.toml`.
- **Periphery** (`just lint-unused`) scans the build's index store for unused declarations and fails on any. Remove what's unused. If code must stay, for example because only a framework reads it, prefer a narrow option in `.periphery.yml`, or else a `// periphery:ignore - <reason>` comment on the declaration.
- **Coverage:** CI writes LumenKit's line coverage, per file and in total, to the test job's summary, and sends it to [Codecov](https://about.codecov.io), as `.github/codecov.yml` configures it. On a pull request, Codecov comments with the coverage of the changed lines and files. Neither fails the build.
- **Documentation:** `just docs` builds LumenKit's documentation from its DocC comments and the `LumenKit.docc` catalog, and fails on any DocC warning, such as a link to a symbol that doesn't exist. Only public declarations appear, so link to an internal one with code font, not a symbol link. Add a new public type to a topic group on the catalog's `LumenKit.md` page. CI builds the documentation for pull requests that change LumenKit and publishes it to [GitHub Pages](https://lumen.ozeranskii.dev/documentation/lumenkit/) from `main`.
- **Website:** [Lumen's website](https://lumen.ozeranskii.dev) is the page in `site/` with LumenKit's documentation under `documentation/`. `scripts/site.sh` adds the README's screenshots from `docs/images` as AVIF and the latest release's download, so the page needs no copies of either. `just site-preview` serves the page alone at `http://127.0.0.1:8000`, and `just docs --site <directory>` writes the whole website. `site/ru/index.html` is the same page in Russian, with the app's Russian names for its scenes and commands. Keep the page's facts in step with the README and both languages in step with each other, the English text in the README's style, and the light demo usable with the keyboard and VoiceOver.
- **lychee** (`just lint-links`) checks the links in the Markdown files. It needs the network, so it isn't part of `just lint`; CI runs it when Markdown changes and every week, and the weekly run opens an issue when a link breaks. Exclude a link only in `lychee.toml`, with the reason.

CI also runs CodeQL's security queries on the Swift sources; findings appear in the repository's **Security** tab and on pull requests, and new high-severity ones block the merge. Dependency review blocks a pull request that adds a dependency, such as a GitHub Action, with a known vulnerability. Every pull request runs every check, and the build jobs skip themselves when nothing they use has changed, so the checks can be required for merging into `main`. CodeQL can't analyze builds with Xcode 27 or Swift 6.4 yet, so its workflow stays on macOS 26 and Xcode 26.2.

When you change the UI, also run `just test-ui`. It opens Lumen in demo mode and runs the system accessibility audit (`performAccessibilityAudit`) on each screen: missing labels, roles and actions, element detection, and hit regions. It isn't part of `just check`, because it takes several minutes and uses the keyboard and pointer while it runs; CI runs it on every pull request that changes the app. The tests build Lumen ad hoc with `Config/UITesting.xcconfig`, under a bundle identifier of their own, so they need no signing team and leave an installed Lumen and its settings alone. Add a test to `UITests/AccessibilityAuditTests.swift` for a new screen. Fix what the audit finds rather than ignoring it; the few issues it ignores, and why, are documented in that file. The contrast audit is left out: on translucent surfaces it fails the system's own text, such as window titles and sidebar rows, so check contrast against the color tokens and their high-contrast variants instead.

CI pins its tools, and Dependabot updates only the GitHub Actions, so update the pins by hand. To move just, XcodeGen, typos, or Periphery to a new release, change the version in its `scripts/ci/install-*.sh` script and copy the new SHA-256 digests from the release, from its `SHA256SUMS` file or the digests GitHub lists for each asset. The versions of actionlint, zizmor, and Vale are pinned in `.github/workflows/lint.yml`, and lychee's in `.github/workflows/links.yml`.

Vale checks the documentation against the Google developer documentation style, with the rules that disagree with the Apple Style Guide turned off in `.vale.ini`. Only warnings and errors fail the check; run `vale --minAlertLevel=suggestion .` to see suggestions too. Add product and technical terms that Vale doesn't know to `.github/styles/config/vocabularies/Lumen/accept.txt`.

If `swift test` can't find the Testing module, use the toolchain's plugins explicitly:

```sh
swift test -Xswiftc -plugin-path -Xswiftc "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing"
```

### Emulated devices

Lumen supports device classes, not particular lights, so test a Matter change against every class it touches. `just emulators` starts an emulated device of each type Lumen supports: on/off and dimmable plug-in units, mounted on/off and dimmable load controls, on/off, dimmable, color temperature, and extended color lights, and a dimmable light behind a bridge. They come from the Matter SDK's reference `all-devices-app`, which the first run builds into `~/Library/Caches/Lumen/connectedhomeip`: about 6 GB and around ten minutes. The script pins the SDK commit; the color temperature and extended color device types came after its last release.

The recipe then opens a debug build with a bundle identifier of its own (`Config/Emulators.xcconfig`), so the test devices get their own keychain items, App Group, and Matter fabric and never reach the Lumen you use every day. It needs your signing team, like `just run`. Add each device with **File > Add Light from Another App** and the setup code the recipe prints, then press Control-C to stop the devices and quit the build. The recipes unregister the builds they make afterwards, so they don't appear beside your Lumen, as in the widget gallery. They keep their state between runs; `just emulators --reset` forgets them.

`just test-emulators` does the same work unattended: it adds each device with its setup code, checks that Lumen offers exactly the controls the device's clusters allow and that it turns on, and removes it again. It takes the keyboard and pointer for about ten minutes, so it runs locally only, not in CI, where the tests skip themselves. Run it before a release and after changing how Lumen reads a device.

`just test-firmware` checks firmware updates against the Matter SDK's `ota-requestor-app` example, a device that downloads updates from an OTA provider. It builds the example in the same SDK checkout, then runs a LumenKit test with Lumen's own controller and OTA provider, its keys in memory: Lumen adds the device, offers it a test image made with the SDK's `ota_image_tool.py`, and the device downloads the image and asks to install it. The script then checks that the device received the image's payload intact. It takes under a minute and needs neither the keyboard nor your signing team. A debug build offers a local image instead of asking the Matter registry when it's launched with `-LumenDevelopmentFirmware <path to an .ota file>`.

The devices carry the Matter SDK's test attestation certificates, which no production root vouches for. Debug builds trust them only when launched with `-LumenDevelopmentPAARoots` and `-LumenDevelopmentCDSigners`, as the recipe does, and release builds don't contain that code. The devices advertise themselves on the loopback interface only, so they're reachable from your Mac alone and the macOS firewall doesn't block them.

Testing with real lights still matters for anything that talks to Matter, Thread in particular: mention in the pull request which light, firmware, and border router you used.

## Code guidelines

- Prefer Apple frameworks and documented APIs over custom solutions, and cite the Apple documentation or technote a design follows in a comment when it isn't obvious.
- Use Matter.framework constants (`MTRClusterIDType`, `MTRAttributeIDType` and so on) instead of raw cluster and attribute numbers.
- Follow the [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) for macOS: standard controls, system text styles, SF Symbols, and a menu command with a keyboard shortcut for every action.
- Document public LumenKit API with `///` comments.
- Add tests to `Packages/LumenKit/Tests` for new logic.

### Localization

English is the source language. Every user-facing string goes through a String Catalog: `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings`, `App/AppShortcuts.xcstrings`, `Extension/InfoPlist.xcstrings`, `Widgets/Localizable.xcstrings`, `Widgets/InfoPlist.xcstrings` or `Packages/LumenKit/Sources/LumenKit/Resources/Localizable.xcstrings`. Build the project so Xcode extracts new strings, then add the Russian translation. To sync every catalog and check that nothing is left untranslated, run the same check as CI:

```sh
just localizations ru
```

CI fails while a string is untranslated or marked for review; if you can't translate one, say so in the pull request. Run the **Lumen (Russian)** scheme to check the translation in the app.

### Manufacturer root certificates

`Packages/LumenKit/Sources/LumenKit/Resources/PAA` holds the approved production PAA roots from the CSA Distributed Compliance Ledger. A monthly workflow opens a pull request when they change; to refresh them by hand, run `scripts/update-paa-roots.sh` (it needs curl, jq, and OpenSSL, and takes a few minutes because the ledger answers slowly). Don't add or edit certificates by hand.

### Screenshots

The README's images in `docs/images` come from demo mode, so they never show a real home. Demo mode is the sample lights that anyone can open from the first-run view or the Help menu (**Explore with Sample Lights**), so it's in Release builds too, as the App Store's guidelines allow a built-in demo mode in place of a demo account. The `-LumenDemo YES` launch argument turns it on, and the app's own commands relaunch Lumen with or without that argument (`App/DemoMode.swift`). It replaces the Matter controller with made-up lights on simulated connections (`Packages/LumenKit/Sources/LumenKit/Demo`). It leaves the fabric, the keychain, and the shared App Group settings alone, refuses to add lights or reset, makes up firmware updates instead of asking the Matter registry, and doesn't browse the network. Keep it that way: demo code must never reach the person's data or devices.

Demo mode also shows its lights in widgets and controls, so they can be captured as the system draws them. The app writes the demo's snapshots under a key of their own in the App Group, next to an expiry an hour ahead, and pushes the expiry back every quarter of an hour while it runs; while that expiry lies ahead, the widget extension reads the demo's snapshots, and its buttons change only those snapshots, without sending a command. Your own snapshots stay as they were. Quitting the demo removes the demo's snapshots and reloads the widgets, and so does the next normal launch; if the demo crashes, widgets reload when the expiry passes.

The code that weakens Lumen's checks for testing, `DevelopmentAttestation` and `DevelopmentFirmware`, stays in Debug builds only; so does the menu bar panel window below.

The menu bar panel's status item is drawn by the system, which can also hide it in a crowded menu bar, so demo mode can show the same panel in a window of its own: add `-LumenMenuBarPanel YES`. That window, too, exists only in Debug builds.

To make the images again:

1. Build the app in Debug and open it in demo mode with the menu bar panel window, on the screen to capture: in English, or `ru` for the App Store's Russian page. A screen opens the main window at 1320 × 860 points, so on a Retina display the overview fits without scrolling. `-LumenDemoScreen`, in Debug builds only, opens it:

   ```sh
   just screenshots-app en light
   ```

2. Capture it. `just screenshot` keeps the system window shadow and saves the PNG file in the user's cache directory, or in `LUMEN_SCREENSHOTS` if that's set. Quit the app before you open the next screen:

   | Name | Screen |
   | --- | --- |
   | `overview` | All Lights |
   | `menu-bar` | The **Menu Bar Panel** window, open beside any screen |
   | `light` | Hallway, with Light Settings open |
   | `lamp` | Desk Lamp, with Light Settings closed |
   | `diagnostics` | Hallway's diagnostics |
   | `add-light` | The add light sheet, over All Lights |
   | `widget-light` | The small Light widget on the desktop |
   | `widget-light-medium` | The medium Light widget on the desktop |
   | `widget-scenes` | The Scenes widget on the desktop |

   ```sh
   just screenshot light
   ```

   The widget screenshots need the three widgets on the desktop: choose **Edit Widgets** from the desktop's shortcut menu and add Lumen's Light widget in both sizes and its Scenes widget. While the demo runs, any Lumen widget you already have shows the demo's lights, and the widget gallery offers them too; don't pick a demo light in a widget you keep, because it disappears when the demo ends.

   A Debug build and the Lumen you use share their bundle identifiers, so the system runs the widget extension of whichever copy it registered last. Launching the Debug build registers its copy; if the widgets still show your lights, the system is still running the other extension, which ends on its own after a while. Afterwards, make the copy you use the registered one again:

   ```sh
   /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /path/to/Lumen.app
   ```

3. Compose the README images in `docs/images`, with `widgets.png` once all three widget screenshots exist, and draw the app icon from the build, then check every image for anything that isn't demo data:

   ```sh
   just screenshots
   ```

   The script behind it, `scripts/screenshots/screenshots.swift`, writes lossless PNG files with the sRGB profile and no other metadata, at the captures' Retina resolution, and oxipng then recompresses them without changing a pixel.

The website's overview is a recording of demo mode instead: the window of all lights as scenes change them together. `-LumenDemoTour YES`, in Debug builds only, opens the window at a fixed size and applies five scenes to every light in turn, one every three seconds, so the lights repeat every 15 seconds. `just tour-video` builds the app, opens it that way, and records 15 seconds of its window with ScreenCaptureKit, without the pointer, so the video loops without a seam. ffmpeg then writes it to `site/assets` in AV1 and in H.264, with a poster of its first frame. `just tour-video ru` records the Russian page's video, in files named `tour-ru`.

## Commits and pull requests

- Write commit messages and pull request titles in English, following [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/): `feat:`, `fix:`, `docs:`, `style:`, `refactor:`, `perf:`, `test:`, `build:`, `ci:`, `chore:`. Use a scope when it helps, for example `fix(lumenkit): …`, and mark breaking changes with `!` or a `BREAKING CHANGE:` footer.
- The history drives releases: `feat` and `fix` commits appear in the changelog and decide the next version, so describe the change from the user's point of view.
- Keep commits small and focused. Pull requests are usually squash-merged, so the pull request title becomes the commit message on `main` and must follow the same convention.
- Fill in the pull request template, link the issue it resolves, and make sure the checks pass.
- Sign your commits: `main` accepts only [signed commits](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification), which you can sign with a GPG or SSH key. To bring a pull request up to date with `main`, rebase it locally with `commit.gpgsign` set, as in `git rebase origin/main`, and push it with `git push --force-with-lease`; the **Update branch** button rewrites the commits without your signature, and the pull request can't merge until they're signed again.
- Resolve every review conversation before merging, CodeRabbit's included.

### Code review

CodeRabbit reviews each pull request that isn't a draft, as `.coderabbit.yaml` configures it. Its comments, pre-merge checks, and risk ratings are suggestions to weigh, not checks: the required checks decide whether a pull request can merge.

- It reviews a pull request's first commits on its own. After you push more, ask for another review with a comment that says `@coderabbitai review`. Its free plan for open source allows about one review an hour, so ask once you've pushed the changes you have.
- Reply in a review conversation to ask it about a comment or to disagree with one. It answers there and remembers what you tell it for later reviews of this repository.
- It resolves a conversation itself when a later commit addresses the comment. Resolve the rest yourself once they're answered.

## Releases

Releases are automated with [release-please](https://github.com/googleapis/release-please). It keeps a release pull request open that updates `CHANGELOG.md` and the app version in `project.yml`; merging that pull request tags the release and publishes it on GitHub. See [Releases](README.md#releases) for what a release contains, and [RELEASING.md](RELEASING.md) for the signed release pipeline.
