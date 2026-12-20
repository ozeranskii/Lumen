import AppKit
import LumenKit
import SwiftUI

/// Where Lumen's project lives on the web.
enum ProjectLinks {
    static let repository = URL(string: "https://github.com/ozeranskii/Lumen")!
    static let help = repository.appending(path: "blob/main/README.md")
    static let license = repository.appending(path: "blob/main/LICENSE")
    static let thirdPartyNotices = repository.appending(path: "blob/main/THIRD_PARTY_NOTICES.md")
    static let privacy = repository.appending(path: "blob/main/PRIVACY.md")
    static let newIssue = URL(string: "https://github.com/ozeranskii/Lumen/issues/new/choose")!

    /// The release notes of the running version.
    static var releaseNotes: URL {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return repository.appending(path: "releases") }
        return repository.appending(path: "releases/tag/v\(version)")
    }
}

/// The About panel and the Help menu, which also starts and ends the sample lights.
///
/// The About panel is the standard one: macOS shows the name, icon, version, build and
/// copyright from the Info.plist, and Lumen adds credits below them: where its source and
/// license are, that it collects no data, the third-party material it includes, and that
/// it isn't affiliated with the Connectivity Standards Alliance, whose trademark Matter is.
struct AppInfoCommands: Commands {
    /// Lumen's lights, the person's or the sample ones.
    let stack: MatterStack
    /// Lumen's updater, whose command follows About Lumen as in other Mac apps.
    let updater: SoftwareUpdater

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Lumen") {
                NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.credits()])
            }
            if updater.isAvailable {
                CheckForUpdatesButton(updater: updater)
            }
        }
        CommandGroup(replacing: .help) {
            Button("Lumen Help") { NSWorkspace.shared.open(ProjectLinks.help) }
            Button("Release Notes") { NSWorkspace.shared.open(ProjectLinks.releaseNotes) }
            Divider()
            if stack.isDemo {
                Button("Exit Sample Lights") { DemoMode.relaunch(showingSampleLights: false, from: stack) }
            } else {
                Button("Explore with Sample Lights") { DemoMode.relaunch(showingSampleLights: true, from: stack) }
            }
            Divider()
            Button("Report an Issue…") { NSWorkspace.shared.open(ProjectLinks.newIssue) }
        }
    }

    /// The About panel's credits, centered in the panel's small system font.
    static func credits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 6
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let credits = NSMutableAttributedString()
        func plain(_ string: String) {
            credits.append(NSAttributedString(string: string, attributes: base))
        }
        func text(_ resource: LocalizedStringResource) {
            plain(String(localized: resource))
        }
        func link(_ resource: LocalizedStringResource, to url: URL) {
            var attributes = base
            attributes[.link] = url
            credits.append(NSAttributedString(string: String(localized: resource), attributes: attributes))
        }
        let separator = " · "

        link("Source Code", to: ProjectLinks.repository)
        plain(separator)
        link("MIT License", to: ProjectLinks.license)
        plain(separator)
        link("Third-Party Notices", to: ProjectLinks.thirdPartyNotices)
        plain("\n")
        text("Lumen collects no data.")
        plain(" ")
        link("Privacy", to: ProjectLinks.privacy)
        plain("\n")
        text(
            "Matter is a trademark of the Connectivity Standards Alliance. Lumen isn’t affiliated with, endorsed by or certified by the Alliance."
        )
        return credits
    }
}
