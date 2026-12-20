# Lumen's development tasks. Run `just` to list them, `just --help` for just itself.
# https://just.systems/man/en/

set minimum-version := "1.56.0"
set default-list
set lazy
set guards
set shell := ["bash", "-euo", "pipefail", "-c"]
set script-interpreter := ["bash", "-euo", "pipefail"]

project := "Lumen.xcodeproj"
scheme := "Lumen"
# The Mac App Store variant of the app (project.yml).
app_store_scheme := "LumenAppStore"
swift_sources := "App AppTests Extension Widgets Shared Packages UITests"

# Build products stay out of the tree, in the user's cache directory, unless overridden.
derived_data := env("LUMEN_DERIVED_DATA", cache_directory() / "Lumen" / "DerivedData")
# The Mac App Store variant builds the same sources into a Lumen.app of its own, so it gets
# derived data of its own: sharing one index store would show Periphery two copies of every
# file and report code as unused.
app_store_data := derived_data + "-AppStore"
# The build number (CFBundleVersion): the number of commits, which grows with every commit
# on main's linear history. Release builds compute it the same way (scripts/release/archive.sh).
build_number := `git rev-list --count HEAD 2>/dev/null || echo 1`
# A Debug build is for this Mac only; a Release build is universal, as releases ship,
# with the arm64e slice of Enhanced Security's pointer authentication (see project.yml).
host_arch := `uname -m`

# Raw screenshots for the README, before `just screenshots` composes them.
screenshots_dir := env("LUMEN_SCREENSHOTS", cache_directory() / "Lumen" / "Screenshots")
debug_app := derived_data / "Build/Products/Debug/Lumen.app"

# The UI tests' ad hoc build (Config/UITesting.xcconfig), apart from the signed one.
ui_test_data := derived_data / "UITesting"
ui_test_results := ui_test_data / "UITests.xcresult"
# The Matter SDK, for its emulated devices, and the build of Lumen that commissions them.
matter_sdk := cache_directory() / "Lumen" / "connectedhomeip"
emulator_data := cache_directory() / "Lumen" / "Emulators"
# LumenKit's documentation, which DocC builds from the package's DocC comments.
docs_data := cache_directory() / "Lumen" / "Documentation"
build_matter_sdk := "scripts/emulators/build-matter-sdk.sh " + quote(matter_sdk)
lsregister := "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# Tools resolved from PATH on first use; `just setup` installs them with Homebrew.
xcodegen := require("xcodegen")
vale := require("vale")
actionlint := require("actionlint")
zizmor := require("zizmor")
shellcheck := require("shellcheck")
screencapture := require("screencapture")
jq := require("jq")
typos := require("typos")
oxipng := require("oxipng")
periphery := require("periphery")
lychee := require("lychee")
ffmpeg := require("ffmpeg")

alias b := build
alias t := test
alias l := lint

# Install the development tools from the Brewfile and sync Vale's style packages.
[group("setup")]
setup:
    brew bundle --file Brewfile
    vale sync

# Show the toolchain and tool versions in use.
[group("setup")]
doctor:
    xcodebuild -version
    swift --version 2>&1 | head -1
    {{ just_executable() }} --version
    @echo "xcodegen $({{ xcodegen }} --version)"
    @echo "$({{ vale }} --version)"
    @echo "derived data: {{ derived_data }}"

# Generate Lumen.xcodeproj from project.yml.
[group("build")]
generate:
    {{ xcodegen }} generate --quiet

# Build the app for this Mac, or universal with --configuration Release. Unsigned by
# default; --signed uses Config/Signing.local.xcconfig. --app-store builds the Mac App
# Store variant, which has no Sparkle.
[arg("signed", long, value="true", help="Sign with your team from Config/Signing.local.xcconfig")]
[arg("strict", long, value="true", help="Fail on any compiler warning, as CI does")]
[arg("app_store", long="app-store", value="true", help="Build the Mac App Store variant, without Sparkle")]
[arg("configuration", long, short="c", pattern="Debug|Release", help="Build configuration")]
[group("build")]
build configuration="Debug" signed="false" strict="false" app_store="false": generate
    @{{ if signed == "true" { if path_exists("Config/Signing.local.xcconfig") == "true" { "true" } else { error("Copy Config/Signing.local.xcconfig.example to Config/Signing.local.xcconfig and set your team.") } } else { "true" } }}
    xcodebuild -project {{ project }} -scheme {{ if app_store == "true" { app_store_scheme } else { scheme } }} \
        -destination {{ if configuration == "Release" { "'generic/platform=macOS'" } else { "'platform=macOS,arch=" + host_arch + "'" } }} \
        -configuration {{ configuration }} -derivedDataPath {{ quote(if app_store == "true" { app_store_data } else { derived_data }) }} \
        CURRENT_PROJECT_VERSION={{ build_number }} -quiet \
        {{ if configuration == "Release" { "ENABLE_POINTER_AUTHENTICATION=YES" } else { "" } }} \
        {{ if strict == "true" { "SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES" } else { "" } }} \
        {{ if signed == "true" { "-allowProvisioningUpdates" } else { "CODE_SIGNING_ALLOWED=NO" } }} build

# Build signed and open the app; --demo shows the sample lights instead of yours.
[arg("demo", long, value="true", help="Start in demo mode with simulated lights")]
[arg("language", long, short="l", pattern="([a-z]{2}(-[A-Za-z]+)?)?", help="App language, such as en or ru")]
[group("build")]
run demo="false" language="": (build "Debug" "true")
    open -n -a {{ quote(derived_data / "Build/Products/Debug/Lumen.app") }} --args \
        {{ if demo == "true" { "-LumenDemo YES" } else { "" } }} \
        {{ if language != "" { "-AppleLanguages '(" + language + ")'" } else { "" } }}

# Build a signed Release and replace ~/Applications/Lumen.app with it.
[confirm("Quit Lumen and replace ~/Applications/Lumen.app with a new Release build?")]
[group("build")]
[script]
install: (build "Release" "true")
    app={{ quote(derived_data / "Build/Products/Release/Lumen.app") }}
    installed=~/Applications/Lumen.app
    # Quit only the installed copy, not demo or test builds, and wait until it has exited
    # so that `open` below launches the new build instead of reactivating the old one.
    osascript -e "tell application \"$installed\" to quit" 2>/dev/null || true
    for _ in {1..50}; do
        pgrep -qf "$installed/Contents/MacOS/Lumen" || break
        sleep 0.2
    done
    mkdir -p ~/Applications
    rm -rf "$installed"
    ditto "$app" "$installed"
    # Re-register the copy so Finder and the Dock pick up a changed icon instead of a cached one.
    {{ lsregister }} -f "$installed"
    open "$installed"

# Archive a signed Release and export the Mac App Store package without uploading it,
# checked as the Mac App Store workflow checks it. Xcode signs with your account's
# distribution certificates and profiles, creating them if your role allows.
[group("build")]
[script]
export-app-store:
    {{ if path_exists("Config/Signing.local.xcconfig") == "true" { "" } else { error("Copy Config/Signing.local.xcconfig.example to Config/Signing.local.xcconfig and set your team.") } }}
    out={{ quote(derived_data / "AppStore") }}
    options="$out/ExportOptions.plist"
    mkdir -p "$out"
    # The workflow signs manually with named certificates and profiles; locally, Xcode
    # picks them, so the manual-only keys go.
    plutil -convert xml1 -o "$options" Config/ExportOptions-AppStore.plist
    plutil -replace signingStyle -string automatic "$options"
    plutil -remove signingCertificate "$options"
    plutil -remove installerSigningCertificate "$options"
    DERIVED_DATA={{ quote(app_store_data) }} CODE_SIGN_STYLE=Automatic SCHEME={{ app_store_scheme }} scripts/release/archive.sh "$out"
    EXPORT_OPTIONS="$options" scripts/release/export.sh "$out"
    echo "{{ style("green") }}$out/app-store/Lumen.pkg{{ NORMAL }}"

# Run LumenKit's tests; pass a test name or pattern to filter.
[arg("filter", long, short="f", help="Run only tests matching this pattern")]
[arg("coverage", long, value="true", help="Collect code coverage for `just coverage`")]
[group("test")]
[working-directory("Packages/LumenKit")]
test filter="" coverage="false":
    swift test {{ if coverage == "true" { "--enable-code-coverage" } else { "" } }} \
        {{ if filter != "" { "--filter " + quote(filter) } else { "" } }}

# Run the app's unit tests (AppTests); like the UI tests, they build ad hoc, with no team.
[group("test")]
[script]
test-app: generate
    products={{ quote(ui_test_data / "Build/Products/Debug") }}
    # The scheme's test action builds the app and its extensions too, which registers
    # them with the system; unregister them afterwards, as test-ui does.
    trap 'scripts/unregister-build.sh "$products"' EXIT
    xcodebuild test -project {{ project }} -scheme {{ scheme }} -destination 'platform=macOS' \
        -xcconfig Config/UITesting.xcconfig -derivedDataPath {{ quote(ui_test_data) }} \
        -only-testing:LumenTests

# Report LumenKit's line coverage, per file and in total, from `just test --coverage`.
[arg("lcov", long, help="Also write the coverage of LumenKit's sources to this LCOV file, as for Codecov")]
[arg("markdown", long, value="true", help="Print a Markdown table, as for a CI job summary")]
[group("test")]
[script]
[working-directory("Packages/LumenKit")]
coverage markdown="false" lcov="":
    report="$(swift test --show-codecov-path)"
    [[ -f "$report" ]] || { echo "No coverage data; run: just test --coverage" >&2; exit 1; }
    if [[ -n {{ quote(lcov) }} ]]; then
        lcov={{ quote(lcov) }}
        [[ "$lcov" == /* ]] || lcov={{ quote(invocation_directory()) }}/"$lcov"
        # The test bundle holds LumenKit's code; leave out the tests and dependencies.
        xcrun llvm-cov export -format=lcov -instr-profile "$(dirname "$report")/default.profdata" \
            "$(swift build --show-bin-path)"/*.xctest/Contents/MacOS/* \
            -ignore-filename-regex '/(Tests|\.build)/' > "$lcov"
    fi
    {{ jq }} -r --argjson markdown {{ markdown }} '
        [.data[0].files[]
            | select(.filename | contains("/Sources/LumenKit/"))
            | {file: (.filename | sub(".*/Sources/LumenKit/"; "")), covered: .summary.lines.covered, lines: .summary.lines.count}]
        | sort_by(.file)
        | def percent: if .lines == 0 then 100 else (.covered * 1000 / .lines | floor) / 10 end;
          {file: "Total", covered: (map(.covered) | add), lines: (map(.lines) | add)} as $total
        | if $markdown then
            "### LumenKit line coverage: \($total | percent)%", "",
            "| File | Lines | Covered |", "|---|--:|--:|",
            (.[] | "| `\(.file)` | \(.covered)/\(.lines) | \(percent)% |"),
            "| **Total** | \($total.covered)/\($total.lines) | **\($total | percent)%** |"
          else
            (.[], $total) | "\(percent | tostring | . + "%" | " " * (6 - length) + .)  \(.covered)/\(.lines)  \(.file)"
          end' "$report"

# Run the UI tests: an accessibility audit of each screen, in demo mode. They take over
# the keyboard and pointer for a few minutes.
[arg("test", long, short="t", pattern="(test[A-Za-z]+)?", help="Run only this test, such as testSettings")]
[group("test")]
[script]
test-ui test="": generate
    products={{ quote(ui_test_data / "Build/Products/Debug") }}
    # Building registers the test app, its widget and setup extensions, and the test
    # runner with the system; unregister them afterwards so they don't appear beside the
    # installed Lumen's.
    trap 'scripts/unregister-build.sh "$products"' EXIT
    rm -rf {{ quote(ui_test_results) }}
    xcodebuild test -project {{ project }} -scheme {{ scheme }} -destination 'platform=macOS' \
        -xcconfig Config/UITesting.xcconfig -derivedDataPath {{ quote(ui_test_data) }} \
        -resultBundlePath {{ quote(ui_test_results) }} \
        -only-testing:LumenUITests{{ if test != "" { "/AccessibilityAuditTests/" + test } else { "" } }}

# Emulate a Matter device of each type Lumen supports, and a light behind a bridge, and
# open a build that can add them. The first run builds the Matter SDK's all-devices-app:
# about 6 GB, around ten minutes.
[arg("reset", long, value="true", help="Forget the devices' fabrics and state")]
[group("test")]
[script]
emulators reset="false": _emulator-build
    products={{ quote(emulator_data / "DerivedData/Build/Products/Debug") }}
    # The build of Lumen quits with the devices; unregister it and its widgets then, so
    # they don't appear beside the installed Lumen's.
    trap 'scripts/unregister-build.sh "$products"' EXIT
    scripts/emulators/start.sh "$({{ build_matter_sdk }})" {{ quote(emulator_data / "devices") }} \
        {{ if reset == "true" { "--reset" } else { "" } }} -- \
        scripts/emulators/open-lumen.sh "$products/Lumen.app"

# Add each emulated device to Lumen and check the controls it gets. The tests use the
# keyboard and pointer for a few minutes.
[group("test")]
[script]
test-emulators: _emulator-build
    products={{ quote(emulator_data / "DerivedData/Build/Products/Debug") }}
    trap 'scripts/unregister-build.sh "$products"' EXIT
    scripts/emulators/start.sh "$({{ build_matter_sdk }})" {{ quote(emulator_data / "devices") }} --reset -- \
        scripts/emulators/run-tests.sh xcodebuild test -project {{ project }} -scheme {{ scheme }} \
        -destination 'platform=macOS' -xcconfig Config/Emulators.xcconfig \
        -derivedDataPath {{ quote(emulator_data / "DerivedData") }} -allowProvisioningUpdates \
        -only-testing:LumenUITests/EmulatedDeviceTests

# Update the Matter SDK's OTA Requestor example through Lumen's controller and OTA
# provider, with a test image: the device downloads it from Lumen and asks to install it.
[group("test")]
test-firmware:
    scripts/emulators/test-firmware.sh "$({{ build_matter_sdk }} ota-requestor)" {{ quote(emulator_data / "ota-requestor") }} -- \
        swift test --package-path Packages/LumenKit --filter FirmwareEmulatorTests

# Build the emulated devices and a build of Lumen of its own (Config/Emulators.xcconfig),
# signed with your team, so test devices never reach the Lumen in everyday use.
[private]
_emulator-build: generate
    {{ if path_exists("Config/Signing.local.xcconfig") == "true" { "" } else { error("Copy Config/Signing.local.xcconfig.example to Config/Signing.local.xcconfig and set your team.") } }}
    {{ build_matter_sdk }} >/dev/null
    xcodebuild -project {{ project }} -scheme {{ scheme }} -destination 'platform=macOS' \
        -configuration Debug -xcconfig Config/Emulators.xcconfig \
        -derivedDataPath {{ quote(emulator_data / "DerivedData") }} -allowProvisioningUpdates -quiet build

# Format Swift sources in place.
[group("lint")]
format:
    swift format format --in-place --recursive --parallel {{ swift_sources }}

# Run every linter at once, as CI does.
[group("lint")]
[parallel]
lint: lint-swift lint-workflows lint-shell lint-docs lint-justfile lint-typos

# Check Swift formatting.
[group("lint")]
lint-swift:
    swift format lint --strict --recursive --parallel {{ swift_sources }}

# Check the GitHub workflows with actionlint and zizmor.
[group("lint")]
lint-workflows: lint-actionlint lint-zizmor

# Check the workflows' syntax, expressions and inline scripts with actionlint.
[group("lint")]
lint-actionlint:
    {{ actionlint }}

# Audit the workflows and Dependabot configuration for security issues with zizmor.
[group("lint")]
lint-zizmor:
    {{ zizmor }} --pedantic .

# Check the shell scripts with ShellCheck.
[group("lint")]
lint-shell:
    {{ shellcheck }} $(git ls-files '*.sh')

# Check the Markdown documentation with Vale.
[group("lint")]
lint-docs: vale-styles
    {{ vale }} .

# Check that this justfile is formatted.
[group("lint")]
lint-justfile:
    {{ just_executable() }} --fmt --check

# Check the spelling of identifiers, comments, and strings with typos (_typos.toml).
[group("lint")]
lint-typos:
    {{ typos }}

# Find unused code with Periphery (.periphery.yml) in a build's index store.
[group("lint")]
lint-unused: build
    {{ periphery }} scan --skip-build --index-store-path {{ quote(derived_data / "Index.noindex/DataStore") }} \
        --strict --quiet {{ if env("GITHUB_ACTIONS", "") == "true" { "--format github-actions" } else { "" } }}

# Check the links in the Markdown documentation with lychee (lychee.toml); needs the network.
[group("lint")]
lint-links:
    {{ lychee }} --config lychee.toml './**/*.md'

# Run what CI runs: lint, test, an unsigned build, and the unused-code scan of it.
[group("test")]
check: lint test build lint-unused

# Export a localization and fail if any string is new or needs review or translation.
[arg("language", pattern="[a-z]{2}", help="Language code to export")]
[group("localization")]
[script]
localizations language="ru": generate
    out="$(mktemp -d)"
    trap 'rm -rf "$out"' EXIT
    xcodebuild -exportLocalizations -project {{ project }} -scheme {{ scheme }} \
        -derivedDataPath {{ quote(derived_data) }} -localizationPath "$out" \
        -exportLanguage {{ language }} -quiet CODE_SIGNING_ALLOWED=NO
    [[ -d "$out/{{ language }}.xcloc" ]] || { echo "No {{ language }} localization was exported." >&2; exit 1; }
    units="$(grep -rhoE '<trans-unit [^>]*>' "$out" | grep -vc 'translate="no"' || true)"
    translated="$(grep -rhoE 'state="(translated|final|signed-off)"' "$out" | wc -l)"
    if ((units != translated)); then
        echo "{{ language }}: $((units - translated)) of $((units)) strings need translation or review:" >&2
        find "$out" -name '*.xliff' -exec xmllint --xpath '//*[local-name()="trans-unit"][not(@translate="no")][not(*[local-name()="target"][@state="translated" or @state="final" or @state="signed-off"])]/*[local-name()="source"]' {} \; >&2 2>/dev/null || true
        echo >&2
        exit 1
    fi
    echo "{{ style("green") }}{{ language }}: every string is translated.{{ NORMAL }}"

# Build LumenKit's documentation with DocC and open it in Xcode, or write Lumen's website,
# the page in site/ with the documentation under documentation/, as GitHub Pages serves it.
# Warnings, such as a broken symbol link, fail the build.
[arg("site", long, help="Write the website for https://lumen.ozeranskii.dev to this directory")]
[group("docs")]
[script]
[working-directory("Packages/LumenKit")]
docs site="":
    # A Release build: the documentation describes what the app ships.
    xcodebuild docbuild -scheme LumenKit -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath {{ quote(docs_data) }} -quiet OTHER_DOCC_FLAGS=--warnings-as-errors
    archive={{ quote(docs_data / "Build/Products/Release/LumenKit.doccarchive") }}
    if [[ -z {{ quote(site) }} ]]; then
        open "$archive"
        exit
    fi
    site={{ quote(site) }}
    [[ "$site" == /* ]] || site={{ quote(invocation_directory()) }}/"$site"
    rm -rf "$site"
    ditto "$archive" "$site"
    # The page replaces DocC's own index.html at the root; DocC serves its pages under
    # documentation/.
    {{ quote(justfile_directory() / "scripts/site.sh") }} "$site"

# Build the website's page without the documentation and serve it at http://127.0.0.1:8000
# to preview it. Its links to the documentation lead nowhere.
[group("docs")]
[script]
site-preview:
    site=$(mktemp -d)
    trap 'rm -rf "$site"' EXIT
    scripts/site.sh "$site"
    echo "Serving Lumen's website at http://127.0.0.1:8000; press Control-C to stop."
    python3 -m http.server 8000 --bind 127.0.0.1 --directory "$site"

# Build and open the demo app for screenshots, with the menu bar panel in a window and, if
# given, a screen open in a window of the screenshots' size.
[arg("language", pattern="en|ru", help="The app's language: en or ru")]
[arg("screen", pattern="(overview|light|lamp|diagnostics|add-light)?", help="The screen to open, as `just screenshot` names it")]
[group("docs")]
screenshots-app language="en" screen="": (build "Debug" "true")
    open -n -a {{ quote(debug_app) }} --args -LumenDemo YES -LumenMenuBarPanel YES \
        -AppleLanguages '({{ language }})' -AppleLocale {{ if language == "ru" { "ru_RU" } else { "en_US" } }} \
        {{ if screen == "" { "" } else { "-LumenDemoScreen " + screen + " -showsLightInspector " + if screen =~ "light|diagnostics" { "YES" } else { "NO" } } }}

# Capture a window of the demo app, with its system shadow, or a desktop widget, for the README.
[arg("name", pattern="overview|menu-bar|light|lamp|diagnostics|add-light|widget-light|widget-light-medium|widget-scenes", help="The screen or desktop widget to capture, as CONTRIBUTING lists them")]
[group("docs")]
[script]
screenshot name:
    pid="$(pgrep -nf {{ quote(debug_app / "Contents/MacOS/Lumen") }})" ||
        { echo "The demo app isn't running; start it with: just screenshots-app" >&2; exit 1; }
    case {{ name }} in
        widget-light) window=(widget Light small) ;;
        widget-light-medium) window=(widget Light medium) ;;
        widget-scenes) window=(widget Scenes medium) ;;
        menu-bar) window=(window "$pid" "Menu Bar Panel") ;;
        *) window=(window "$pid") ;;
    esac
    id="$(swift scripts/screenshots/screenshots.swift "${window[@]}")"
    mkdir -p {{ quote(screenshots_dir) }}
    {{ screencapture }} -l "$id" {{ quote(screenshots_dir / name + ".png") }}
    echo "{{ style("green") }}{{ screenshots_dir / name + ".png" }}{{ NORMAL }}"

# Record the website's video: the demo app's window as its lights go through the scenes
# (-LumenDemoTour), encoded into site/assets as AV1 and H.264 with a poster of its first
# frame. The tour repeats every 15 seconds, so a 15-second recording loops without a seam.
[arg("language", pattern="en|ru", help="The app's language: en, or ru for site/ru's video, with -ru in its file names")]
[group("docs")]
[script]
tour-video language="en": (build "Debug" "true")
    binary={{ quote(debug_app / "Contents/MacOS/Lumen") }}
    suffix={{ if language == "en" { "" } else { "-" + language } }}
    # The recording finds the window by the newest process, so it must be the one this opens.
    if pgrep -f "$binary" >/dev/null; then
        echo "The demo app is already running; quit it first, so the video shows this language." >&2
        exit 1
    fi
    open -n -a {{ quote(debug_app) }} --args -LumenDemo YES -LumenDemoTour YES \
        -AppleLanguages '({{ language }})' -AppleLocale {{ if language == "ru" { "ru_RU" } else { "en_US" } }}
    for _ in $(seq 40); do
        pid="$(pgrep -nf "$binary")" && id="$(swift scripts/screenshots/screenshots.swift window "$pid" 2>/dev/null)" && break
        sleep 0.5
    done
    [[ -n "${id:-}" ]] || { echo "The demo app's window didn't appear." >&2; exit 1; }
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    # The first scene comes after 3 seconds; from then on, the lights repeat.
    sleep 5
    mkdir -p {{ quote(screenshots_dir) }}
    raw={{ quote(screenshots_dir) }}/tour$suffix.mov
    # The video skips the recording's first second, while the window settles.
    swift scripts/screenshots/screenshots.swift record "$id" 16.5 "$raw"
    filters="trim=start=1:duration=15,setpts=PTS-STARTPTS,fps=30,scale=1600:-2:flags=lanczos,format=yuv420p"
    tags=(-color_primaries bt709 -color_trc bt709 -colorspace bt709 -an -movflags +faststart)
    {{ ffmpeg }} -loglevel error -y -i "$raw" -vf "$filters" -c:v libsvtav1 -crf 40 -preset 4 -g 300 \
        "${tags[@]}" site/assets/tour$suffix-av1.mp4
    {{ ffmpeg }} -loglevel error -y -i "$raw" -vf "$filters" -c:v libx264 -crf 27 -preset veryslow \
        -profile:v high "${tags[@]}" site/assets/tour$suffix-h264.mp4
    poster="$(mktemp -d)/poster.png"
    {{ ffmpeg }} -loglevel error -y -i site/assets/tour$suffix-h264.mp4 -frames:v 1 "$poster"
    sips -s format avif -s formatOptions 60 "$poster" --out site/assets/tour$suffix.avif >/dev/null
    ls -l site/assets/tour$suffix-av1.mp4 site/assets/tour$suffix-h264.mp4 site/assets/tour$suffix.avif

# Compose the README images in docs/images from the captures, draw the app icon, and
# recompress them without changing a pixel.
[group("docs")]
screenshots:
    swift scripts/screenshots/screenshots.swift compose {{ quote(screenshots_dir) }} docs/images
    swift scripts/screenshots/screenshots.swift icon {{ quote(debug_app) }} docs/images
    {{ oxipng }} --opt max --strip safe --quiet docs/images/*.png

# Refresh the bundled Matter PAA roots from the CSA ledger (takes a few minutes).
[group("maintenance")]
paa-roots:
    scripts/update-paa-roots.sh

# Remove generated build products and the generated project.
[confirm("Delete the derived data and Lumen.xcodeproj?")]
[group("maintenance")]
clean:
    rm -rf {{ quote(derived_data) }} {{ project }}

# Download Vale's style packages once; later runs skip this.
[private]
vale-styles:
    ?[[ ! -d .github/styles/Google ]]
    {{ vale }} sync
