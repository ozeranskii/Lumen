# ``LumenKit``

Control Matter lights directly over Thread and Wi-Fi, without a home hub.

## Overview

LumenKit is the core of Lumen, a macOS app for Matter lights. It runs Lumen's own Matter controller and fabric with Matter.framework, adds lights to that fabric, and follows each light's state through attribute reports. It describes each light by its Matter device type and by the clusters and attributes it reports. It never relies on a vendor or model.

The app, its widgets, and its setup extension share LumenKit. The app runs the controller through ``MatterStack``; the widgets read ``LightSnapshot`` values that the app stores and send their changes through ``LightRemote``.

LumenKit is part of Lumen's source and has no stable API of its own. See the [Lumen repository](https://github.com/ozeranskii/Lumen) for the app, how to build it, and how to contribute.

## Topics

### Essentials

- ``MatterStack``
- ``LightAccessory``
- ``LightID``

### Light state

- ``LightKind``
- ``LightDeviceType``
- ``LightCapabilities``
- ``LightColor``
- ``LightColorMode``
- ``StartUpBehavior``
- ``TransitionPreset``
- ``LightScene``
- ``LightMath``

### Adding lights

- ``SetupCode``
- ``CommissionableDevice``
- ``CommissioningEvent``
- ``SystemSetupCommissioner``
- ``ThreadBorderRouter``
- ``ThreadBorderRouterBrowser``

### Firmware updates

- ``FirmwareUpdate``
- ``FirmwareStatus``

### Widgets and other processes

- ``LightSnapshot``
- ``LightSnapshotStore``
- ``LightRemote``
- ``LightCommand``

### Diagnostics

- ``DeviceDiagnostics``
- ``DeviceSnapshot``
- ``MatterValue``

### Sample lights

- ``DemoHome``
- ``DemoWidgets``

### Errors

- ``LumenError``
