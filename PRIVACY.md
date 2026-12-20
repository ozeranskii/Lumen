# Privacy policy

_Effective December 20, 2026._

Lumen is a Mac app that controls Matter lights on your home network. It's built to work without collecting anything about you. This policy applies to Lumen and its extensions and widgets, however you install them: from the Mac App Store, from a release on GitHub, or built from source.

## The short version

Lumen collects no data. It has no accounts, no analytics, no advertising, no crash reporting of its own, and no server. Nothing about you, your home, or your lights is sent to the developer.

## What stays on your Mac

To do its job, Lumen keeps some information on your Mac, and only there:

- **Your lights:** their names, rooms, Matter node IDs, and the state Lumen last read from them, such as on or off, brightness, and color.
- **Lumen's Matter keys:** the keys and certificates of Lumen's own Matter fabric. They're generated on your Mac, in the Secure Enclave where available, and stored in the macOS keychain.
- **Your settings**, such as whether Lumen appears in the menu bar.

Lumen's widgets and extensions read the same information through an App Group and a keychain access group that only Lumen's own code can use.

## Network connections Lumen makes

- **Your lights.** Lumen talks to your lights over your local network, and over Thread through your Thread border router. This traffic stays in your home and uses Matter's encrypted sessions.
- **Firmware updates.** Only when you check for or install a firmware update, Lumen asks the Distributed Compliance Ledger of the Connectivity Standards Alliance (`on.dcl.csa-iot.org`) for the light's newest firmware. The request contains only the light's vendor ID, product ID, and firmware version numbers, which identify a product model rather than you or your light. When you install an update, Lumen downloads the firmware image from the address the light's manufacturer published in that ledger.

- **Lumen updates.** Lumen installed from a release on GitHub checks for a new version of itself once a day, unless you turn that off in **Lumen → Settings… → Software Update**, and whenever you choose **Check for Updates…**. It downloads the update feed and any update from GitHub (`github.com` and GitHub's download servers). The request names Lumen and its version, as every web request names its app; Lumen sends no information about your Mac with it. Lumen from the Mac App Store gets its updates through the App Store instead.

Those servers, run by the Connectivity Standards Alliance, by the manufacturer and by GitHub, receive what any web server receives, such as your IP address, and their own privacy policies apply to it. Lumen sends them nothing else.

## Apple's services

When you add a light through the macOS Matter setup screen, macOS runs that screen, and Apple's privacy policy applies to it. If you've chosen to share analytics with app developers in macOS settings, Apple may share crash reports and usage statistics for apps you got from the App Store with their developers; you control this in **System Settings → Privacy & Security → Analytics & Improvements**.

## Sharing

Lumen doesn't share, sell, or rent any information, because it has none to share.

## Retention and deletion

Everything Lumen keeps stays on your Mac until you delete it. To delete it all, choose **Lumen → Settings… → Reset Lumen…**, which removes your lights, Lumen's fabric and keys, and its stored data. To remove a single light, choose **Remove from Lumen…** for it. Because nothing is collected, there's nothing for the developer to delete on your behalf.

## Permissions

Lumen asks for access to your local network to find and control your lights. You can turn that off at any time in **System Settings → Privacy & Security → Local Network**; Lumen then can't reach your lights.

## Children

Lumen collects no data from anyone, including children.

## Changes

If this policy changes, the new version replaces this one with a new effective date, and Lumen's release notes list the change. Its history is in this repository.

## Contact

Lumen is developed by Sergei Ozeranskii. Send questions about this policy or your privacy to [privacy@ozeranskii.dev](mailto:privacy@ozeranskii.dev), or ask in [Lumen's issues](https://github.com/ozeranskii/Lumen/issues). To report a security problem, follow [SECURITY.md](SECURITY.md).
