<!-- Matter's Multi-Admin and Apple's product names, such as HomePod (2nd generation), are proper names. -->
<!-- vale Google.WordListCase["Admin"] = NO -->
<!-- vale Google.Ordinal["2nd"] = NO -->

<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Lumen's app icon, a white light bulb on an amber tile">
</p>

<h1 align="center">Lumen</h1>

<p align="center"><strong>Your Matter lights, right from your Mac.</strong></p>

<p align="center">
  <a href="https://github.com/ozeranskii/Lumen/releases/latest"><img src="https://img.shields.io/github/v/release/ozeranskii/Lumen" alt="Latest release"></a>
  <a href="https://github.com/ozeranskii/Lumen/actions/workflows/ci.yml"><img src="https://github.com/ozeranskii/Lumen/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/ozeranskii/Lumen/actions/workflows/lint.yml"><img src="https://github.com/ozeranskii/Lumen/actions/workflows/lint.yml/badge.svg" alt="Lint"></a>
  <a href="https://github.com/ozeranskii/Lumen/actions/workflows/codeql.yml"><img src="https://github.com/ozeranskii/Lumen/actions/workflows/codeql.yml/badge.svg" alt="CodeQL"></a>
  <a href="https://lumen.ozeranskii.dev/documentation/lumenkit/"><img src="https://img.shields.io/badge/docs-DocC-blue?logo=swift" alt="Documentation"></a>
  <a href="https://codecov.io/gh/ozeranskii/Lumen"><img src="https://codecov.io/gh/ozeranskii/Lumen/graph/badge.svg" alt="Coverage"></a>
  <a href="https://coderabbit.ai"><img src="https://img.shields.io/coderabbit/prs/github/ozeranskii/Lumen?label=CodeRabbit%20reviews&amp;labelColor=171717&amp;color=FF570A" alt="CodeRabbit reviews"></a>
  <a href="https://scorecard.dev/viewer/?uri=github.com/ozeranskii/Lumen"><img src="https://api.scorecard.dev/projects/github.com/ozeranskii/Lumen/badge" alt="OpenSSF Scorecard"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-26.2%2B-blue?logo=apple" alt="macOS 26.2+">
  <img src="https://img.shields.io/badge/Swift-6.2-orange?logo=swift" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/Matter-over%20Thread-green" alt="Matter over Thread">
</p>

<p align="center">
  <img src="docs/images/hero.png" width="900" alt="Lumen's overview of six lights grouped by room, with scenes and a card for each light, and beside it the menu bar panel with the same lights and their brightness, color temperature, and color sliders">
</p>

A native macOS app that controls Matter lights directly, from white and color bulbs to plugs and the lights behind a Matter bridge, with no vendor cloud and no third-party software. It's tested with the **Aqara LED Bulb T2 (E27, CCT)**. Lumen runs its own Matter fabric on your Mac, controls several lights at once and works side by side with Apple Home.

## Contents

- [Features](#features)
- [Screenshots](#screenshots)
- [Why Matter over Thread](#why-matter-over-thread)
- [Supported devices](#supported-devices)
- [Requirements](#requirements)
- [Installing](#installing)
- [Building from source](#building-from-source)
- [Adding a light](#adding-a-light)
- [Trying Lumen without lights](#trying-lumen-without-lights)
- [Using Lumen](#using-lumen)
- [Shortcuts and Siri](#shortcuts-and-siri)
- [Localization](#localization)
- [Architecture](#architecture)
- [Privacy and security](#privacy-and-security)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
- [Releases](#releases)
- [License](#license)

## Features

- **Lights as the hero:** a dark-only interface where each light glows in its real color and brightness: on its tile, on its page, and across the stage behind them.
- **Light control:** on/off, brightness, color temperature and color, each shown only for lights that support it. The temperature range comes from the light (`ColorTempPhysicalMin/MaxMireds`), and color temperature and color can be changed while the light is off (`ExecuteIfOff`).
- **Any Matter light:** bulbs, light strips, plugs and switches, and every light behind a Matter bridge, each as its own light. See [Supported devices](#supported-devices).
- **Scenes** for one light or all at once: Relax, Reading, Focus, Daylight, and Night Light, plus the color scenes Sunset, Ocean, and Forest.
- **Rooms and order:** put lights in rooms, control a room at once, and drag lights to reorder them. Rooms and order are Lumen's own and stay on the Mac.
- **Group control:** All Lights, each room, the Light menu, and the menu bar extra.
- **Power-on behavior** after a power loss (`StartUpOnOff`): on, off, the previous state, or the opposite of it, when the light supports it.
- **Names on the light:** the name is stored on the light itself (`NodeLabel`), so every Matter controller sees it. Lights that share a device keep their names in Lumen.
- **Identify Light:** the light blinks (Identify cluster).
- **Live state:** updates arrive in real time through a Matter subscription, including changes made in Home.
- **Device details:** manufacturer, model, firmware and serial number; for a light behind a bridge, those of the bridged device.
- **Firmware updates:** Lumen looks up the device's newest firmware in the Matter registry and installs it over Matter as the device's OTA provider, after checking it against the checksum the manufacturer published. See [Firmware updates](#firmware-updates).
- **Diagnostics:** everything the device reports, from its Thread signal, uptime, and reboots to every cluster and attribute, with a plain-text report for bug reports. See [Diagnostics](#diagnostics).
- **Clean removal:** Lumen removes only its own fabric from the light (`RemoveFabric`); the light stays in other apps.
- **System setup:** new lights are added with the system Matter setup flow (MatterSupport). macOS handles the QR code, Bluetooth discovery, and Thread credentials; the Home app isn't needed. Lights already in another app are added with a pairing code (Multi-Admin).
- **Automation:** Shortcuts, Spotlight, and Siri (App Intents) turn lights and rooms on or off, toggle lights, set brightness, color temperature, or color, and apply scenes. Schedules and global keyboard shortcuts come from the Shortcuts app.
- **Setup help:** the first-run view and the setup-code sheet show whether the network has a Thread border router. The sheet also lists devices on the network whose pairing mode is on, shows which one matches the code, and explains what's wrong when the input isn't a Matter code.
- **Widgets and controls:** a widget for a light and one for scenes on the desktop and in Notification Center, and Control Center and menu bar controls that turn a light on or off or apply a scene. They work while Lumen isn't running.
- **Menu bar and Dock:** Lumen can hide its Dock icon and live in the menu bar; when it's in the Dock, its Dock menu turns all lights on or off and applies scenes.
- **Software updates:** the app from a GitHub release checks for a new version once a day and installs it with Sparkle, after checking its signature. See [Installing](#installing).
- **Sample lights:** try every feature without Matter lights or a Thread network. See [Trying Lumen without lights](#trying-lumen-without-lights).
- **Localized** in English and Russian (String Catalogs).

## Screenshots

The screenshots show Lumen's sample lights, which are made up, rather than anyone's home.

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/light.png" alt="The page of a teal color light, with brightness, color temperature, color, and saturation sliders, and its settings beside them: name, room, behavior after power loss, and what the device reports about itself">
      <p><strong>Every light, in full.</strong> Sliders for whatever the light supports, and its settings in the inspector.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/lamp.png" alt="The page of a warm white desk lamp at 60 percent and 2,700 K, with brightness and color temperature sliders and the scenes below them">
      <p><strong>Only what the light can do.</strong> A white bulb gets brightness and color temperature, and the page glows in its color.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/diagnostics.png" alt="The diagnostics sheet for a light, listing the manufacturer, vendor ID, model, product ID, hardware and firmware versions, manufacturing date, Matter version, and serial number the device reports">
      <p><strong>Diagnostics.</strong> What the device reports about itself, ready to copy into a bug report.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/add-light.png" alt="The sheet for adding a light from another app, which confirms a Thread network was found, explains how to get a setup code, and has a field for the code">
      <p><strong>Add a light from another app.</strong> Lumen joins as one more controller, so the light keeps working where it is.</p>
    </td>
  </tr>
</table>

## Why Matter over Thread

| | Matter over Thread | Zigbee |
|---|---|---|
| T2 factory mode | ✅ default | requires reflashing through the Aqara app |
| What the Mac needs | a Thread border router many people already have (HomePod mini, Apple TV 4K, etc.) | a USB Zigbee coordinator and a third-party stack (Zigbee2MQTT, etc.) |
| macOS support | system **Matter.framework** | none |
| Standard | open (CSA), IPv6, end-to-end encryption (CASE/PASE) | proprietary vendor extensions |
| Multiple controllers | ✅ Multi-Admin: Lumen and Home work side by side | one coordinator |

A Mac has neither a Thread nor a Zigbee radio, so "no hardware at all" is physically impossible. Thread needs the least: the Mac talks to the light over IPv6 through an existing Thread border router, while Zigbee would need a separate dongle and a non-native stack. Matter exposes everything the T2 supports by the standard, and it is the only path Apple officially supports.

According to the CSA, the T2 E27 CCT is Matter 1.3, Vendor ID 0x115F (Lumi/Aqara), device type 0x010C (Color Temperature Light), Thread transport.

## Supported devices

Lumen controls any certified Matter device whose endpoints have one of these device types from the Matter Device Library, over Thread, Wi‑Fi or Ethernet:

| Device type | ID | Lumen shows |
|---|---|---|
| On/Off Light | 0x0100 | power |
| Dimmable Light | 0x0101 | power, brightness |
| Color Temperature Light | 0x010C | power, brightness, color temperature |
| Extended Color Light | 0x010D | power, brightness, color temperature, color |
| On/Off Plug-in Unit, Dimmable Plug-in Unit | 0x010A, 0x010B | power, and brightness for a dimmable one |
| Mounted On/Off Control, Mounted Dimmable Load Control | 0x010F, 0x0110 | power, and brightness for a dimmable one |

Lumen reads each endpoint's clusters from its Descriptor cluster, the color features from Color Control's `ColorCapabilities` (or its `FeatureMap` until that arrives), and the brightness range from Level Control's `MinLevel` and `MaxLevel`, so a control appears only when the light supports it and spans the light's own range. Color uses `MoveToHueAndSaturation` when the light supports hue and saturation, and otherwise `MoveToColor` with the CIE 1931 chromaticity of the sRGB color. Wi‑Fi and Ethernet devices need no Thread border router.

- **Bridges** (an Aggregator endpoint, such as Philips Hue Bridge, Aqara and SmartThings hubs with Matter bridging): every bridged light appears in Lumen, with its name, details and reachability from the Bridged Device Basic Information cluster. Lights the bridge adds later appear on their own.
- **Devices with several lights**, such as light strips with zones or multi-gang switches: each endpoint is its own light, named after the device with its number until you rename it.
- **Removing** works on a whole device, because Matter fabrics belong to devices, not endpoints: removing one light of a bridge or strip removes all of them, and Lumen says so first.

Devices without Matter, such as Zigbee lights not exposed through a Matter bridge or Wi‑Fi lights that work only with their vendor's cloud, can't be controlled.

## Requirements

- **macOS 26.2 or later**, for `MTRCommissioningOperation`.
- **A Thread border router** on the same network: HomePod mini, HomePod (2nd generation), Apple TV 4K with Ethernet, or another. You don't need one to try Lumen with its [sample lights](#trying-lumen-without-lights).
- **Bluetooth**, to add new lights with the system setup flow. Lights already in another app only need a pairing code.

To build Lumen yourself, you also need Xcode 26.2 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and an Apple ID for signing; a free Apple ID (Personal Team) is enough. See [Building from source](#building-from-source).

## Installing

1. Download `Lumen-X.Y.Z.dmg` from [Lumen's website](https://lumen.ozeranskii.dev) or the [latest release](https://github.com/ozeranskii/Lumen/releases/latest).
2. Open it and drag **Lumen** to **Applications**.
3. Open Lumen from **Applications**, and allow it to find devices on your local network when macOS asks.

The disk image is signed with Developer ID and notarized by Apple, so macOS opens it without a warning.

Lumen keeps itself up to date: once a day it checks the latest release on GitHub and offers the new version with its release notes, and **Lumen → Check for Updates…** checks right away. The update is the release's disk image, which Lumen installs only if it carries the EdDSA signature of Lumen's releases and a valid code signature. **Lumen → Settings… → Software Update** turns the daily check off or lets Lumen install updates by itself when it quits. Your lights, rooms, and keys are kept. Version 2.2.1 and earlier don't update themselves; install the next version from its disk image once.

To check that a download is the one this repository built, compare it with the release's checksums and its build attestation, made by GitHub Actions:

```sh
shasum --algorithm 256 --check SHA256SUMS --ignore-missing
gh attestation verify Lumen-X.Y.Z.dmg --repo ozeranskii/Lumen
```

The `SHA256SUMS` of 2.2.0 doesn't match its disk image, because it was written before the notarization ticket was stapled to the image; check that image with `gh attestation verify` instead.

[RELEASING.md](RELEASING.md) describes how releases are built, signed, and published.

## Building from source

1. Install [just](https://just.systems) and the other development tools, then create your local signing configuration:

   ```sh
   brew install just
   just setup
   cp Config/Signing.local.xcconfig.example Config/Signing.local.xcconfig
   ```

2. Set `DEVELOPMENT_TEAM` in `Config/Signing.local.xcconfig` to your team ID. Xcode shows it in **Settings → Accounts**; it's also the OU of your "Apple Development" certificate:

   ```sh
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
   ```

   The file is git-ignored, so your team ID stays out of the repository.

3. Generate the project and open it:

   ```sh
   just generate
   open Lumen.xcodeproj
   ```

   The first time, `just generate` also builds [Sparkle](https://sparkle-project.org), the update framework, from its source on GitHub into the git-ignored `Vendor` folder, which takes a minute (`scripts/sparkle.sh`). A build of your own doesn't update itself, because it has no update key; see [RELEASING.md](RELEASING.md).

4. Select the **Lumen** scheme and run it (⌘R).

To build from the command line instead:

```sh
just build --configuration Release --signed   # or: just install, to replace ~/Applications/Lumen.app
```

Run LumenKit's tests and the app's unit tests with:

```sh
just test
just test-app
```

`just` lists every other task, from linting to checking translations; see [CONTRIBUTING](CONTRIBUTING.md#development-setup).

### About signing

Signing with a development team is required, but a free Apple ID (Personal Team) is enough:

- The data protection keychain (`keychain-access-groups`) is authorized by the provisioning profile that Xcode creates automatically.
- The App Group uses the macOS team-prefixed form (`<TeamID>.dev.ozeranskii.Lumen`), which needs no profile.
- Bundle identifiers are unique across all teams. If Xcode reports that Lumen's is unavailable, set `LUMEN_BUNDLE_ID` to one of your own in `Config/Signing.local.xcconfig`; everything else derives from it.
- **Personal Team profiles expire after 7 days.** Build from Xcode again to renew them.

An unsigned build (`CODE_SIGNING_ALLOWED=NO`, as in CI) compiles, but it can't store fabric keys in the keychain, so it can't control lights.

## Adding a light

**A new or reset light.** Press **⌘N**. macOS shows its Matter setup sheet: scan or enter the code from the base or the packaging, and the system finds the light over Bluetooth and joins it to your Thread network. Lumen's setup extension then adds it to Lumen's fabric, verifying it against CSA certificates, and saves the name you chose on the light.

**A light already in Home, SmartThings, or another app.**

1. Turn on the light's pairing mode in the app that controls it. In Home, select the light, then **Accessory Settings → Turn On Pairing Mode**; other apps offer it in the light's settings, often as sharing with another app or service.
2. In Lumen, choose **File → Add Light from Another App…** (⌥⌘N) and paste the code (11 digits or `MT:…`). Under **Ready to Pair Nearby**, the light appears once its pairing mode is on, marked when it matches the code.
3. Lumen establishes a secure session, verifies the light, and adds it to its fabric. The light keeps working in the other app.

**Thread border router.** The first-run view and the setup-code sheet show whether Lumen found a Thread border router (the `_meshcop._udp` service) and the name of its Thread network. If none is found, Lumen can't reach Thread lights; see [Troubleshooting](#troubleshooting).

**Which code to use.** A Matter setup code is 11 digits (`1234-567-8901`) or a QR code starting with `MT:`, printed next to the Matter logo on the light or on a card in the box. Barcodes with the model and serial number, such as `ZNLDP13LM/SN0123456789`, aren't setup codes. Lumen can't add a light without its code: the code proves you have the device, so no app can take over a light just because it can see it on the network.

To factory-reset the T2, turn the power on and off 5–10 times in a row about one second apart; check the light's manual for the exact count.

## Trying Lumen without lights

To explore Lumen before you have a Matter light, click **Explore with Sample Lights** on the first-run view, or choose **Help → Explore with Sample Lights**. Lumen relaunches with six made-up lights in four rooms: one of each kind it supports, and one that doesn't respond. Everything works on them as on real lights: power, brightness, color temperature and color, scenes, rooms, names, the menu bar extra, widgets and controls, diagnostics, and a firmware update.

The sample lights are simulated: Lumen starts no Matter controller, so it doesn't reach your network, your lights, its fabric, or its keys, and it doesn't ask the Matter registry for firmware. Their rooms and names start afresh each time, adding a light and **Reset Lumen…** are turned off, and your widgets show the sample lights from a store of their own. The sidebar shows **Sample Lights** while they're on. To go back to your own lights, click **Exit Sample Lights** in the sidebar or choose **Help → Exit Sample Lights**; quitting Lumen ends them too.

## Using Lumen

Lumen is dark only: the window is a dark stage, and the only color on it comes from your lights. The sidebar floats on Liquid Glass over the stage and lists **All Lights**, each room, and each light; the amber **+** button at its top adds a light (Control-click it to add one from another app). The sidebar works like any Mac sidebar: use the arrow keys or type a name to move through it, drag lights to reorder them, hide it with the toolbar button, or drag its edge to resize it. Choose **Room** in a light's context menu or in its settings inspector to put it in a room or start a new one. A room disappears when its last light leaves it. Drag the window by any empty part of its background.

- **All Lights and rooms** light the top of the stage with the color of each light that's on, and show a tile for each light, lit from its orb with its color and brightness. Click the orb on a tile to turn the light on or off, or the tile to open the light. The switch next to the title turns all of them on or off.
- **A light's page** shows the light as a glowing orb; click it to turn the light on or off. Large sliders set brightness, color temperature and, on color lights, color and saturation, and scene tiles apply a scene. A light that only switches on and off shows just its power. The glow breathes while the light identifies itself.
- **The settings inspector** (**View → Show Light Settings**, ⌃⌘I, or the inspector button at the trailing end of the toolbar on a light's page) opens beside the page and holds the light's name, room, power-on behavior, firmware updates, device details, and **Remove from Lumen…**. Press Escape to close it.

Animations follow the light's real changes, including changes made in other apps, and become simple fades with **Reduce Motion**. **Increase Contrast** makes borders solid, brightens secondary text, and dims the glows behind text, and **Reduce Transparency** makes the sidebar, toolbar, and menu bar panel opaque. Lumen keeps running when you close the window, so the menu bar extra stays available.

### Scenes

| Scene | Color temperature | Brightness |
|---|---|---|
| Relax | 2700 K | 40% |
| Reading | 4000 K | 80% |
| Focus | 5000 K | 100% |
| Daylight | 6500 K | 100% |
| Night Light | 2700 K | 3% |
| Sunset | orange, or 2200 K | 60% |
| Ocean | blue, or 6500 K | 70% |
| Forest | green, or 4000 K | 60% |

The light uses the nearest color temperature it supports. Color scenes appear when at least one of the lights can show a color; white lights take the scene's color temperature instead, and lights that can't dim just turn on.

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘N | Add Light (system setup) |
| ⌥⌘N | Add Light from Another App |
| ⌘↩ | Turn the selected light, room or all lights on/off |
| ⌥⌘I | Identify the selected light |
| ⇧⌘↩ | Turn All On |
| ⌥⇧⌘↩ | Turn All Off |
| ⌃⌘I | Show or hide the light's settings inspector |
| ⌘, | Settings |

**Light → Scene** applies a scene to the selected light or room, or to every light when **All Lights** is selected; **Light → Scene for All** always applies it to every light. **Light → Remove from Lumen…** removes the selected light.

### Menu bar extra

The menu bar extra uses the system's panel material, tinted faintly by the lights that are on. It shows a module for each light, grouped by room: the light's orb, which turns it on or off, and, while the light is on, sliders for what it supports: brightness, color temperature, and color. It also turns all lights on or off and applies scenes to all of them. When Lumen has no lights yet, it offers **Add Light…**. Turn it off in **Settings → General → Show in Menu Bar**, or turn off **Show in Dock** to keep Lumen only in the menu bar; one of the two always stays on.

### Widgets and controls

Add them like any other: widgets from **Edit Widgets** on the desktop or in Notification Center, controls from **Edit Controls** in Control Center, from where you can also drag them to the menu bar.

- **Light** widget (small or medium): the light's orb, name, room, and state, with a brightness bar for lights that dim. Click the orb to turn the light on or off. To choose the light, Control-click the widget and edit it.
- **Scenes** widget (medium): buttons that apply a scene to all lights, each symbol in the color of its scene's light; color scenes appear only when a light can show color.
- **Light** control: turns the chosen light on or off and shows whether it's on.
- **Lighting Scene** control: applies the chosen scene to all lights.

Widgets show each light as Lumen last saw it; Lumen updates them whenever a light changes. Their actions work without Lumen running: the widget extension controls the lights itself, with its own identity on Lumen's fabric. In tinted and clear widget styles, the glow gives way to the system's accent rendering.

### Settings

- **General:** Open at Login, Show in Menu Bar, Show in Dock.
- **Software Update** (in the app from a GitHub release): Check for Updates Automatically, Download and Install Automatically, **Check Now**, and when Lumen last checked.
- **Lighting:** how long brightness, color temperature, and color changes take, from Instant to the smoothest setting.
- **Security:** Allow Unverified Devices (off by default), where the fabric keys live (Secure Enclave or Keychain) and the controller's node ID.
- **Reset Lumen…** deletes Lumen's fabric and all its keys. Lights stay in other apps.

### Diagnostics

**Light Settings → Diagnostics…** shows what the light's device reports, read from Lumen's subscription; **Refresh** reads it from the device again.

- **Summary cards** for the diagnostic clusters the device has, and only those: the device's identity (Basic Information), uptime, reboots and the last boot reason (General Diagnostics), the Thread role, channel, network, and each neighbor's signal and link quality, marking the parent when the device is attached as a child (Thread Network Diagnostics), memory (Software Diagnostics), and the controllers the device belongs to (Operational Credentials).
- **All Clusters** lists every endpoint with its device types, each cluster with its revision and commands, and every attribute with its value. Endpoints and clusters come from the Descriptor cluster and names from Matter.framework, so it works the same for any device; IDs that Matter.framework doesn't know, such as a manufacturer's own clusters, show in hexadecimal.
- **Copy Report** copies all of it as text for a bug report, leaving out serial numbers, unique IDs, and operational certificates.

Lights that share a device, such as a bridge's lights, share its diagnostics.

### Firmware updates

**Light Settings → Firmware Update** shows for devices that can update over Matter, which have the cluster for receiving updates (`OTA Software Update Requestor`).

1. **Check for Update** asks the [CSA Distributed Compliance Ledger](https://csa-iot.org/certification/distributed-compliance-ledger/), where manufacturers record each certified software version, for a newer version of the device's product. Lumen offers a version only if the ledger marks it valid, it applies to the installed version, and the manufacturer published an HTTPS image address and a SHA-256 checksum.
2. **Update…** downloads the image and checks its size, checksum, and Matter OTA header against the ledger; Lumen doesn't use an image that differs in any of them.
3. Lumen then announces itself to the device as its OTA provider (`AnnounceOTAProvider`). The device downloads the image from Lumen over the Matter network (BDX), with the progress in the card, and asks Lumen before installing it. It restarts on the new firmware, and Lumen shows the version the device reports. Keep Lumen open until the download finishes; if you quit Lumen or relaunch it for the sample lights during an update, it asks first.

The update is for the whole device, so lights that share a device update together. Lights behind a bridge update through the bridge's own app. Many manufacturers publish images in the ledger only for some products, or update their devices through their own apps instead; Lumen then reports the firmware as up to date.

## Shortcuts and Siri

Lumen provides these actions in the Shortcuts app, Spotlight and Siri:

| Action | What it does |
|---|---|
| Turn Light On or Off | Turns a light on or off. |
| Toggle Light | Turns a light on if it's off, or off if it's on. |
| Set Brightness | Sets a light's brightness (1–100%) and turns it on. |
| Set Color Temperature | Sets a light's color temperature (2000–6500 K). |
| Set Color | Sets a color light's color: red, orange, yellow, green, cyan, blue, purple, or pink. |
| Apply Lighting Scene | Applies a scene to one light, or to all lights if none is chosen. |
| Turn All Lights On or Off | Turns every light on or off. |
| Turn Room On or Off | Turns every light in a room on or off. |
| Apply Lighting Scene to Room | Applies a scene to every light in a room. |

Actions that ask a light for something it can't do, such as a color on a white light, stop with an explanation. Shortcuts saved with an earlier version of Lumen keep working.

App Shortcuts work without any setup. For example, say or type:

- "Turn on the lights with Lumen"
- "Turn off *Kitchen* with Lumen"
- "Toggle *Desk Lamp* with Lumen"
- "Set *Relax* lighting with Lumen"

Actions run in the Lumen app process and use its running Matter controller.

**Schedules.** In the Shortcuts app on macOS 26, choose **Automation → New Automation → Time of Day** (a time, sunrise or sunset) and add a Lumen action, such as **Apply Lighting Scene** with Night Light at 22:00. Lumen must be running, for example with **Open at Login**.

**Global keyboard shortcuts.** Make a shortcut with a Lumen action, then in its details choose **Add Keyboard Shortcut**.

## Localization

English is the source language; Lumen is translated into Russian. Strings live in String Catalogs: `App/Localizable.xcstrings`, `App/InfoPlist.xcstrings`, `App/AppShortcuts.xcstrings`, `Extension/InfoPlist.xcstrings`, `Widgets/Localizable.xcstrings`, `Widgets/InfoPlist.xcstrings` and LumenKit's own `Localizable.xcstrings`. To see Lumen in Russian, run the **Lumen (Russian)** scheme. See [CONTRIBUTING.md](CONTRIBUTING.md#localization) to add or update a translation.

## Architecture

```
App/                     SwiftUI app (Xcode target, generated from project.yml)
  Intents/                 App Intents and App Shortcuts
  Views/                   Design system, main window, menu bar extra, Settings, menu commands
  SoftwareUpdater          Software updates with Sparkle, in the Developer ID build only
  UpdatePolicy             When an update shows, and when Lumen relaunches into it
AppStore/                Info.plist and entitlements of the Mac App Store variant, without Sparkle
AppTests/                Unit tests of the app's own logic
Extension/               MatterSupport extension (system accessory setup)
Widgets/                 WidgetKit extension: widgets and controls
Shared/                  Sources compiled into both the app and the widget extension
Packages/LumenKit/       Logic shared by the app and the extensions, plus tests
  Matter/MatterStack       The app's controller, its nodes and the list of lights
  Matter/MatterNode        One MTRDevice per node; finds its lights in the Descriptor cluster
  Matter/LumenController   Starts an MTRDeviceController for the app or an extension
  Matter/LightRemote       Controls lights from an extension with a short-lived controller
  Matter/FabricIdentity    Root CA, controller certificates with an admin CAT, NOC issuance
  Matter/SystemSetupCommissioner  Commissioning inside the setup extension
  Matter/KeyStore          P-256 keys in the Secure Enclave, stored in the Keychain
  Matter/ControllerStorage MTRDeviceControllerStorageDelegate (secrets → Keychain)
  Matter/Commissioner      MTRCommissioningOperation + device attestation
  Matter/SetupCode         Validates setup codes typed or pasted by the user
  Matter/CommissionableBrowser  Lists devices in pairing mode on the network
  Matter/ThreadBorderRouterBrowser  Finds Thread border routers on the network
  Light/LightAccessory     One endpoint: OnOff / LevelControl / ColorControl / BridgedDeviceBasicInformation
  Light/LightCommand       Light commands, scene steps, and the endpoint commands they send
  Light/LightSnapshot      A light's recorded state, shared with the widget extension
  Light/LightTypes         Light IDs, capabilities, colors and Matter device types
  Light/LightMath          Unit conversions, sRGB ↔ CIE 1931 chromaticity, scenes
  Diagnostics/             Every attribute a node reports, decoded generically, and a summary
  Support/SharedContainer  App Group defaults and the light registry (order, rooms, names)
  Resources/PAA            Manufacturer root certificates from the CSA ledger (DCL)
scripts/update-paa-roots.sh  Refreshes Resources/PAA; a monthly workflow opens a PR
scripts/sparkle.sh       Builds Sparkle from source, with arm64e, into the git-ignored Vendor/
Config/                  Shared build settings; your signing team goes in Signing.local.xcconfig
project.yml              XcodeGen project definition (Lumen.xcodeproj is generated, not committed)
```

The [LumenKit documentation](https://lumen.ozeranskii.dev/documentation/lumenkit/) describes its public types, grouped by topic. It's built with DocC from the source on `main`, and `just docs` builds it locally.

Design decisions follow Apple's documentation:

- **Own Matter fabric**: `MTRDeviceController(parameters:)` with `MTRDeviceControllerExternalCertificateParameters` (Apple, *Onboarding a Matter device*).
- **Keys**: `SecureEnclave.P256.Signing.PrivateKey`, saved through `dataRepresentation` in the data protection keychain (*Storing CryptoKit Keys in the Keychain*, TN3137).
- **Commissioning**: `MTRCommissioningOperation` with `MTRCommissioningDelegate`. Lumen's certificate issuer assigns each light its node ID.
- **Attestation**: `productAttestationAuthorityCertificates` with production PAA roots. Unverified devices are rejected by default.
- **Matter constants**: cluster and attribute IDs come from Matter.framework (`MTRClusterIDType`, `MTRAttributeIDType`); cached state is read in one batch with `readAttributePaths`.
- **Light list**: `nodesWithStoredData` from the Matter.framework storage, plus a registry in the App Group shared with the extension that also keeps the order, rooms and the names of lights that share a device (Matter has no room attribute and no name per endpoint). A light is a node and an endpoint (`LightID`); each node has one `MTRDevice` and one subscription, and its lights come from the Descriptor cluster's `DeviceTypeList` and `ServerList` (`descriptorClusters`), so they follow when a bridge adds or removes a light.
- **Diagnostics**: a snapshot of the `MTRDevice` cache (`readAttributePaths` with a wildcard path) or a fresh `MTRBaseDevice` read not filtered by fabric, decoded by data-value type; names come from `MTRClusterNameForID`, `MTRAttributeNameForID`, `MTRRequestCommandNameForID`, and `MTRDeviceType`.
- **Capabilities**: a light offers only the controls its clusters and Color Control `ColorCapabilities` (or feature map) allow, and commands it can't follow aren't sent.
- **Discovery**: `startBrowseForCommissionables` reads the `_matterc._udp` DNS-SD service. Lumen has no Bluetooth access; new lights are found by the system setup flow. Thread border routers are found with Network.framework's `NWBrowser` and the `_meshcop._udp` service that the Thread specification defines.
- **Stored data**: the fabric record carries a format version; a newer one than the app understands stops the controller with an explanation instead of misreading it.
- **Adding lights**: `MatterAddDeviceRequest` and a `MatterAddDeviceExtensionRequestHandler` extension (*Adding Matter support to your ecosystem*). The app and the extension are separate controllers on one fabric, each with its own node ID, key, and storage. Both certificates carry the CASE Authenticated Tag `0x4C55_0001`, and lights grant Administer to that tag (`adminSubject`), so either controller can manage any light.
- **Automation**: App Intents with `AppEntity`/`EntityQuery`, `AppShortcutsProvider`, and `AppDependencyManager` to reach the running controller.
- **Widgets and controls**: WidgetKit with `AppIntentConfiguration`, interactive `Button(intent:)`, and `ControlWidgetToggle`/`ControlWidgetButton` with `AppIntentControlConfiguration`. On macOS 26 the system runs a widget's or control's intent in the widget extension (*Configuring the runtime behavior of your app intents*), so the extension is a third controller on the fabric, like the setup extension; it reads each light's capabilities and ranges from snapshots the app keeps in the App Group, and sends only commands the light supports. The app reloads widgets and controls when a snapshot changes, and timelines otherwise never refresh on their own.
- **Software updates**: [Sparkle](https://sparkle-project.org) 2, built from source because its prebuilt framework has no arm64e slice. It reads the latest release's `appcast.xml`, requires the feed and the update to carry the EdDSA signature of Lumen's releases, and installs through its sandboxed installer service. Gentle reminders keep an update found in the background from taking focus. The Mac App Store variant (`LumenAppStore` in `project.yml`) leaves Sparkle out, since the App Store updates it (App Review Guidelines 2.4.5).
- **Networking**: App Sandbox, `network.client` and `network.server` (Matter runs over UDP), `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_matter._tcp`, `_matterc._udp`, `_matterd._udp`, `_meshcop._udp`) (TN3179).
- **Localization**: English source strings in String Catalogs (`Localizable`, `InfoPlist`, `AppShortcuts`), Russian translation; LumenKit ships its own catalog.
- **UI**: Liquid Glass chrome over a dark content layer of Lumen's own, following the Human Interface Guidelines' split between the two (*Materials*: "Don't use Liquid Glass in the content layer"). The chrome is standard: a `NavigationSplitView` whose `List` sidebar floats on glass with system selection, keyboard navigation, type-select, and `onMove` reordering; a unified toolbar without a title or background (`toolbar(removing: .title)`, `toolbarBackgroundVisibility`) whose items group on glass, with `ToolbarSpacer` keeping the inspector toggle on the trailing edge and `glassProminent` marking the one primary action, Add Light; the standard `inspector` for a light's settings; and the system material for the menu bar panel. The stage, lit by the lights that are on, extends beneath the sidebar with `backgroundExtensionEffect()` and fades under the toolbar with a soft `scrollEdgeEffectStyle`. Dark only is deliberate: the lights are the content, the case the *Dark Mode* guidelines allow for, so `NSApp.appearance` sets it app-wide, reaching sheets, alerts, and menus, and there's no appearance setting. `Views/DesignSystem.swift` holds the type scale (SF Pro Rounded titles, SF Pro text, SF Mono values and labels), spacing, radii, sizes, halos, surfaces, buttons, and the switch; text fields use `ConcentricRectangle` to stay concentric with their card. Colors are asset catalog tokens (`Canvas`, `Recess`, `Surface`, `SurfaceRaised`, `Hairline`, `TextPrimary`/`Secondary`/`Tertiary`, the amber `AccentColor`, `Positive`, `Caution`, `Danger`) with Increase Contrast variants; secondary text meets 7:1 on the canvas, cards, and the sidebar, and every text color meets WCAG AA. The orbs, tiles, and capsule sliders are custom artwork built from standard SwiftUI primitives, so keyboard and VoiceOver keep working: tiles are buttons, switches and orbs are toggle styles, and sliders expose a standard `Slider` to accessibility (`accessibilityRepresentation`) and respond to the arrow keys. Animations honor Reduce Motion. Menu commands, the Settings window, alerts, and confirmation dialogs stay standard. Also SF Symbols, an Icon Composer app icon, `MenuBarExtra(isInserted:)` with `.menuBarExtraStyle(.window)`, `Settings`, and `SMAppService` for launch at login.

## Privacy and security

- **No cloud, no accounts, no analytics.** Lumen talks only to your lights: over your local network, and over Thread through the border router. It has no server, and it goes to the internet only for updates. When you check for or install a firmware update, it asks the Distributed Compliance Ledger of the Connectivity Standards Alliance (CSA) for the device's newest version, sending only the vendor ID, product ID, and version numbers, and downloads the image from the address the manufacturer published there. The app from a GitHub release also checks GitHub for a new version of itself, once a day unless you turn that off, and sends no information about your Mac.
- **Your own fabric.** Lumen is its own Matter administrator with its own root certificate authority. It doesn't share keys with Apple Home or a vendor, and removing a light from Lumen removes only Lumen's fabric.
- **Keys stay on the Mac.** Fabric keys are P-256 keys generated in the Secure Enclave where available (otherwise in software) and stored in the data protection keychain, shared only with Lumen's own extensions through a keychain access group. Matter.framework's controller secrets go to the keychain too.
- **Verified devices.** Lumen checks each light's device attestation against the CSA production PAA roots bundled with the app and refuses lights that fail, unless you turn on **Allow Unverified Devices** (meant only for your own or test devices).
- **Sandboxed.** The app and its extensions run in the App Sandbox with the hardened runtime and Enhanced Security, and use only network, keychain, and App Group entitlements. The app from a GitHub release also reaches Sparkle's installer service, through the two Mach service names that Sparkle's sandboxing guide lists.

The full [privacy policy](PRIVACY.md) says what Lumen keeps on the Mac and which connections it makes. To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Troubleshooting

**"Controller Failed to Start" or a keychain error in a build of your own.** Lumen must be signed with your team so the keychain access group is authorized. Check `DEVELOPMENT_TEAM` in `Config/Signing.local.xcconfig`, run `just generate` and build from Xcode again.

**A build of your own stopped launching after a week.** The Personal Team provisioning profile expired after 7 days. Build and run from Xcode again to renew it; your lights and keys are kept.

**A light is unreachable.** Make sure the Thread border router is on and on the same network as the Mac, and that Lumen is allowed in **System Settings → Privacy & Security → Local Network**. The setup-code sheet (⌥⌘N) shows whether Lumen can see a border router. Lights that lost power show as unreachable until they rejoin the Thread network.

**⌘N opens the setup-code sheet instead of the system setup.** The system Matter setup flow isn't available on this Mac, so Lumen falls back to a pairing code. Add the light to Home or another app first, then turn on pairing mode there and use ⌥⌘N.

**"No Thread border router found."** Lumen reaches Thread lights through a border router on the same network as the Mac, such as HomePod mini, HomePod (2nd generation), Apple TV 4K with Ethernet, or a SmartThings hub. Check that it's on, that the Mac is on the same network (not a guest network or a separate VLAN), and that Lumen is allowed in **System Settings → Privacy & Security → Local Network**.

**Adding a light fails with an attestation error.** The light's certificate doesn't chain to a production PAA root. Check that the light is genuine and up to date. Turn on **Settings → Allow Unverified Devices** only for your own or test devices.

**A slider or scene is missing.** Lumen shows only what the light reports in its Descriptor and Color Control clusters. A light that has just been added may take a moment to report; if a control stays missing, the light doesn't support it.

**A light behind a bridge doesn't appear.** Only lights the bridge exposes over Matter appear. Check the bridge's app for which devices it shares with Matter; new ones appear in Lumen once the bridge adds them.

**Open at Login doesn't stick.** Allow Lumen in **System Settings → General → Login Items**.

**Moving to a new Mac.** Lumen's fabric keys live in this Mac's Secure Enclave and can't be exported, by design. On a new Mac, add the lights to Lumen again; if Lumen was a light's only controller, reset the light first.

**"Lumen's data was saved by a newer version."** Install the [latest release](https://github.com/ozeranskii/Lumen/releases/latest), or build the latest source.

**Lights are gone after updating from 1.2.0 or earlier.** Lumen's bundle identifier changed from `com.ozeranskii.Lumen` to `dev.ozeranskii.Lumen`, which gives it a new keychain group, App Group and data, so it starts on a new fabric. Before updating, use **Settings → Reset Lumen…** in the old build, so your lights leave its fabric; then add them again in the new one. If you've updated already, reset a light that Lumen was the only controller of, and remove the old fabric from the others in the app that also controls them.

**Starting over.** **Settings → Reset Lumen…** deletes Lumen's fabric and keys. Lights stay in other apps; reset the light itself if Lumen was its only controller.

To collect logs for a bug report, see [CONTRIBUTING.md](CONTRIBUTING.md#collecting-logs).

## Contributing

Bug reports, feature requests, and pull requests are welcome. For anything larger than a small fix, open an issue first. See [CONTRIBUTING.md](CONTRIBUTING.md) for the development setup, checks and commit conventions, [SUPPORT.md](SUPPORT.md) for where to ask questions, and the [Code of Conduct](CODE_OF_CONDUCT.md).

## Releases

Releases are automated with [release-please](https://github.com/googleapis/release-please) from [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/): each release has a tag, an entry in `CHANGELOG.md` and a GitHub release.

Each release since 2.2.0 also has a disk image signed with Developer ID and notarized by Apple, its debug symbols, and a `SHA256SUMS` file, and since 2.3.0 the `appcast.xml` that Lumen updates itself from; see [Installing](#installing). [RELEASING.md](RELEASING.md) describes the pipeline.

## License

Lumen is released under the [MIT License](LICENSE). The bundled Matter PAA root certificates come from the CSA Distributed Compliance Ledger and are also distributed in [project-chip/connectedhomeip](https://github.com/project-chip/connectedhomeip) under the Apache License 2.0, and the release builds include [Sparkle](https://github.com/sparkle-project/Sparkle) under its MIT License; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Lumen isn't affiliated with or certified by the Connectivity Standards Alliance, Apple, or Aqara.
