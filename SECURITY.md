# Security policy

Lumen runs its own Matter fabric: it creates a root certificate authority, issues operational certificates to the lights it adds, and keeps the fabric's private keys on your Mac. A flaw in that code could let someone control your lights or join your fabric, so security reports are welcome.

## Supported versions

Only the latest release and the `main` branch receive security fixes.

## Reporting a vulnerability

**Please don't report security issues in public issues, pull requests, or discussions.**

Report them privately through GitHub's [private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately) instead:

1. Open the repository's **Security** tab, or go straight to [the report form](https://github.com/ozeranskii/Lumen/security/advisories/new).
2. Choose **Report a vulnerability** and fill in the form.

If that button isn't available to you, contact the maintainer, Sergei Ozeranskii ([@ozeranskii](https://github.com/ozeranskii)), privately through the contact details on the maintainer's GitHub profile and ask for a private channel. Don't include the details in the first message.

A helpful report includes:

- what an attacker can do and what they need (network access, a light on the fabric, local access to the Mac, and so on);
- the steps to reproduce, or a proof of concept;
- the Lumen version or commit, the macOS version and the light's model and firmware.

## What to expect

- An acknowledgement within 7 days.
- An assessment and, if the report is confirmed, a plan for a fix. Fixes are released as soon as they are ready.
- Credit in the release notes and the security advisory, unless you prefer to stay anonymous.

## Scope

In scope:

- fabric identity: the root CA, controller and device certificates and the CASE Authenticated Tag that grants Administer (`Packages/LumenKit/Sources/LumenKit/Matter/FabricIdentity.swift`);
- key handling: Secure Enclave and keychain storage (`KeyStore.swift`, `ControllerStorage.swift`, `P256Keypair.swift`);
- commissioning and device attestation (`Commissioner.swift`, `SystemSetupCommissioner.swift`, the bundled PAA roots and `scripts/update-paa-roots.sh` with its workflow, which refresh them);
- the data shared through the App Group by the app and its setup and widget extensions, and the widget extension's own controller (`LightRemote.swift`);
- the app's entitlements and sandbox configuration (`project.yml`);
- the release pipeline that signs and notarizes builds (`.github/workflows/sign-release.yml`, `scripts/release/`), including how it handles signing secrets; see [RELEASING.md](RELEASING.md).

Out of scope:

- vulnerabilities in macOS, Matter.framework, MatterSupport or light firmware; report those to Apple or the manufacturer;
- issues that need an already compromised Mac or user account;
- a light added with **Allow Unverified Devices** turned on, which skips device attestation by design.
