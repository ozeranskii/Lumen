// Builds the README images from screenshots of Lumen's demo mode.
//
//   swift scripts/screenshots/screenshots.swift window <pid> [title]
//       Prints the ID of the process's largest window, or of the window with that title,
//       for `screencapture -l <id>`.
//
//   swift scripts/screenshots/screenshots.swift widget <kind> <small|medium>
//       Prints the ID of a desktop widget's window of that kind and size, such as Light or
//       Scenes, as the system draws it.
//
//   swift scripts/screenshots/screenshots.swift icon <app> <output>
//       Writes the app's icon, as the system draws it, to <output>/icon.png.
//
//   swift scripts/screenshots/screenshots.swift record <window ID> <seconds> <output.mov>
//       Records the window, without the pointer, for the website's video. The recording
//       has that window only, so other windows in front of it don't appear.
//
//   swift scripts/screenshots/screenshots.swift compose <shots> <output>
//       Reads overview.png, menu-bar.png, light.png, lamp.png, diagnostics.png and
//       add-light.png from <shots> and writes hero.png and one PNG per gallery screenshot to <output>;
//       with widget-light.png, widget-light-medium.png and widget-scenes.png there, also
//       widgets.png.
//
// Uses only AppKit, CoreGraphics, ImageIO and ScreenCaptureKit, and keeps no metadata but
// the color profile.
// See CONTRIBUTING.md.

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import Synchronization
import UniformTypeIdentifiers

let gallery = ["light", "lamp", "diagnostics", "add-light"]
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func window(of pid: Int32, titled title: String?) -> Int? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return
        windows
        .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
        .filter { title == nil || ($0[kCGWindowName as String] as? String) == title }
        .max { area($0) < area($1) }?[kCGWindowNumber as String] as? Int
}

/// The desktop widget of a kind in a size: a small widget is square, a medium one about
/// twice as wide as tall. The system draws desktop widgets in Notification Center's windows,
/// below the desktop icons, titled with the widget's kind.
func widget(kind: String, medium: Bool) -> Int? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return
        windows
        .filter { ($0[kCGWindowOwnerName as String] as? String) == "Notification Center" }
        .filter { ($0[kCGWindowLayer as String] as? Int ?? 0) < 0 && ($0[kCGWindowName as String] as? String) == kind }
        .first { isWide($0) == medium }?[kCGWindowNumber as String] as? Int
}

func isWide(_ window: [String: Any]) -> Bool {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    return (bounds["Width"] ?? 0) > 1.5 * (bounds["Height"] ?? 0)
}

func area(_ window: [String: Any]) -> Double {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
}

func load(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fail("can't read \(url.path)") }
    return image
}

/// How many pixels a canvas has per unit of its layout. The captures are Retina, so at 2
/// the windows keep about their captured sharpness instead of being scaled down.
let pixelScale = 2

/// A canvas laid out in units of `pixelScale` pixels; an opaque one leaves the alpha
/// channel out of the PNG.
func canvas(width: Int, height: Int, opaque: Bool = true, scale: Int = pixelScale) -> CGContext {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    guard
        let context = CGContext(
            data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: alpha.rawValue)
    else { fail("can't create a \(width)×\(height) canvas") }
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    return context
}

/// A near-black stage lit by the colors of the demo's lights: amber, teal and warm white.
func drawBackdrop(in context: CGContext) {
    let size = context.boundingBoxOfClipPath.size
    context.setFillColor(CGColor(srgbRed: 0.043, green: 0.047, blue: 0.055, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    let glows: [(x: CGFloat, y: CGFloat, radius: CGFloat, color: CGColor)] = [
        (0.12, 0.18, 0.62, CGColor(srgbRed: 0.97, green: 0.66, blue: 0.28, alpha: 0.34)),
        (0.80, 0.30, 0.55, CGColor(srgbRed: 0.27, green: 0.86, blue: 0.80, alpha: 0.26)),
        (0.50, 1.05, 0.50, CGColor(srgbRed: 1.00, green: 0.90, blue: 0.76, alpha: 0.14)),
    ]
    let extent = max(size.width, size.height)
    for glow in glows {
        let center = CGPoint(x: size.width * glow.x, y: size.height * glow.y)
        let gradient = CGGradient(
            colorsSpace: colorSpace, colors: [glow.color, glow.color.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(
            gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: extent * glow.radius,
            options: [])
    }
}

/// Draws a capture that already carries the system's window shadow.
func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
    context.draw(image, in: rect)
}

/// Draws a capture without a shadow, such as the menu bar panel, with a shadow like a menu's.
func drawWithShadow(_ image: CGImage, in rect: CGRect, context: CGContext) {
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -rect.width * 0.03), blur: rect.width * 0.12,
        color: CGColor(gray: 0, alpha: 0.55))
    context.draw(image, in: rect)
    context.restoreGState()
}

func fitted(_ image: CGImage, width: CGFloat) -> CGSize {
    CGSize(width: width, height: width * CGFloat(image.height) / CGFloat(image.width))
}

func fitted(_ image: CGImage, height: CGFloat) -> CGSize {
    CGSize(width: height * CGFloat(image.width) / CGFloat(image.height), height: height)
}

/// PNG chunks a README image keeps: the image itself and its color, nothing that describes
/// where or how it was made.
let keptChunks: Set<String> = ["IHDR", "PLTE", "tRNS", "IDAT", "IEND", "sRGB", "iCCP", "gAMA", "cHRM"]

func writePNG(_ image: CGImage, to url: URL) {
    let encoded = NSMutableData()
    guard
        let destination = CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil)
    else { fail("can't encode \(url.lastPathComponent)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("can't encode \(url.lastPathComponent)") }
    // ImageIO adds an Exif chunk of its own; each chunk carries its own checksum, so
    // leaving one out keeps the file valid.
    let png = encoded as Data
    var output = png.prefix(8)
    var offset = 8
    while offset + 12 <= png.count {
        let length = png[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
        let type = String(decoding: png[offset + 4..<offset + 8], as: UTF8.self)
        let end = offset + 12 + length
        if keptChunks.contains(type) { output.append(png[offset..<end]) }
        offset = end
    }
    do { try output.write(to: url) } catch { fail("can't write \(url.path)") }
    print(url.path)
}

/// The overview with the menu bar panel beside it, the pair centered on the canvas.
func composeHero(overview: CGImage, panel: CGImage, to url: URL) {
    let (width, height): (CGFloat, CGFloat) = (1800, 1044)
    let context = canvas(width: Int(width), height: Int(height))
    drawBackdrop(in: context)
    // A capture with the system shadow has a transparent margin around the window.
    let window = fitted(overview, width: 1368)
    let margin = window.width * shadowMargin(of: overview)
    let side = fitted(panel, height: 936)
    let overlap: CGFloat = 32
    let pair = window.width - 2 * margin + side.width - overlap
    let left = (width - pair) / 2
    draw(
        overview,
        in: CGRect(
            x: left - margin, y: (height - window.height) / 2, width: window.width,
            height: window.height), context: context)
    drawWithShadow(
        panel,
        in: CGRect(
            x: left + window.width - 2 * margin - overlap, y: (height - side.height) / 2 - 7,
            width: side.width, height: side.height), context: context)
    writePNG(context.makeImage()!, to: url)
}

/// The share of a capture's width that its shadow takes up on each side.
func shadowMargin(of image: CGImage) -> CGFloat {
    guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
    let row = image.height / 2
    let alpha = image.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue
    let alphaOffset =
        alpha == CGImageAlphaInfo.premultipliedFirst.rawValue || alpha == CGImageAlphaInfo.first.rawValue
        ? 0 : 3
    var column = 0
    // The window starts where the shadow turns opaque.
    while column < image.width / 2,
        bytes[row * image.bytesPerRow + column * image.bitsPerPixel / 8 + alphaOffset] < 250
    {
        column += 1
    }
    return CGFloat(column) / CGFloat(image.width)
}

/// One screenshot on the backdrop.
func composeFramed(_ image: CGImage, to url: URL) {
    let (width, height): (CGFloat, CGFloat) = (880, 600)
    let context = canvas(width: Int(width), height: Int(height))
    drawBackdrop(in: context)
    let window = fitted(image, width: width * 0.98)
    let size = window.height > height * 0.98 ? fitted(image, height: height * 0.98) : window
    draw(
        image,
        in: CGRect(
            x: (width - size.width) / 2, y: (height - size.height) / 2, width: size.width,
            height: size.height), context: context)
    writePNG(context.makeImage()!, to: url)
}

/// The small Light widget beside the medium one, and the Scenes widget below them,
/// as the desktop lays them out.
func composeWidgets(small: CGImage, medium: CGImage, scenes: CGImage, to url: URL) {
    let (width, height): (CGFloat, CGFloat) = (880, 600)
    let context = canvas(width: Int(width), height: Int(height))
    drawBackdrop(in: context)
    // The layout in the captures' pixels, then scaled to fit the canvas.
    let gap: CGFloat = 32
    let rowWidth = CGFloat(small.width + medium.width) + gap
    let layout = CGSize(
        width: max(rowWidth, CGFloat(scenes.width)),
        height: CGFloat(max(small.height, medium.height) + scenes.height) + gap)
    let scale = min(width * 0.9 / layout.width, height * 0.9 / layout.height)
    let origin = CGPoint(x: (width - layout.width * scale) / 2, y: (height - layout.height * scale) / 2)
    func place(_ image: CGImage, x: CGFloat, y: CGFloat) {
        let rect = CGRect(
            x: origin.x + x * scale, y: origin.y + y * scale,
            width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        draw(image, in: rect, context: context)
    }
    let top = CGFloat(scenes.height) + gap
    place(small, x: 0, y: top)
    place(medium, x: CGFloat(small.width) + gap, y: top)
    place(scenes, x: 0, y: 0)
    writePNG(context.makeImage()!, to: url)
}

/// The icon at 128 points on a 2x canvas, as Finder and the Dock draw it.
@MainActor
func writeIcon(of app: URL, to url: URL) {
    let icon = NSWorkspace.shared.icon(forFile: app.path)
    let pixels = 256
    let context = canvas(width: pixels, height: pixels, opaque: false, scale: 1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.current = nil
    writePNG(context.makeImage()!, to: url)
}

/// Reports the end of a recording, once its file is complete.
///
/// The delegate can report the end before anyone waits for it, and can report it once
/// only, so the outcome is kept until ``wait()`` asks for it.
final class RecordingFinish: NSObject, SCRecordingOutputDelegate, Sendable {
    private struct State {
        var outcome: Result<Void, any Error>?
        var continuation: CheckedContinuation<Void, any Error>?
    }

    private let state = Mutex(State())

    func wait() async throws {
        try await withCheckedThrowingContinuation { continuation in
            let outcome = state.withLock { state in
                if state.outcome == nil { state.continuation = continuation }
                return state.outcome
            }
            if let outcome { continuation.resume(with: outcome) }
        }
    }

    private func finish(with outcome: Result<Void, any Error>) {
        let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
            guard state.outcome == nil else { return nil }
            state.outcome = outcome
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(with: outcome)
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        finish(with: .success(()))
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        finish(with: .failure(error))
    }
}

/// Records a window at its full pixel size and 60 frames a second, without the pointer.
func record(window id: CGWindowID, seconds: Double, to url: URL) async throws {
    // ScreenCaptureKit needs the process's connection to the window server, which a
    // command-line tool makes by starting an application object. That one mustn't become
    // active, so the recorded window stays the active one.
    _ = await MainActor.run { NSApplication.shared.setActivationPolicy(.prohibited) }
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
    guard let window = content.windows.first(where: { $0.windowID == id }),
        let display = content.displays.first(where: { $0.frame.contains(window.frame.origin) })
    else { fail("no window \(id) on a display") }
    // The part of the display under the window, with only that app in it. A capture of
    // the window itself would show the system's sharing indicator in its title bar.
    let others = content.applications.filter { $0.processID != window.owningApplication?.processID }
    let filter = SCContentFilter(display: display, excludingApplications: others, exceptingWindows: [])
    let configuration = SCStreamConfiguration()
    let scale = CGFloat(filter.pointPixelScale)
    configuration.sourceRect = window.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    configuration.width = Int(window.frame.width * scale)
    configuration.height = Int(window.frame.height * scale)
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    configuration.showsCursor = false

    let output = SCRecordingOutputConfiguration()
    output.outputURL = url
    output.outputFileType = .mov
    output.videoCodecType = .hevc
    let finish = RecordingFinish()
    let recording = SCRecordingOutput(configuration: output, delegate: finish)

    try? FileManager.default.removeItem(at: url)
    let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
    try stream.addRecordingOutput(recording)
    try await stream.startCapture()
    try await Task.sleep(for: .seconds(seconds))
    try await stream.stopCapture()
    try await finish.wait()
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("window", 2), ("window", 3):
    guard let pid = Int32(arguments[1]), let id = window(of: pid, titled: arguments.count == 3 ? arguments[2] : nil)
    else { fail("no such window for that process") }
    print(id)
case ("widget", 3):
    guard ["small", "medium"].contains(arguments[2]),
        let id = widget(kind: arguments[1], medium: arguments[2] == "medium")
    else { fail("no \(arguments[2]) \(arguments[1]) widget on the desktop") }
    print(id)
case ("icon", 3):
    let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    await MainActor.run {
        writeIcon(of: URL(fileURLWithPath: arguments[1]), to: output.appending(path: "icon.png"))
    }
case ("record", 4):
    guard let id = CGWindowID(arguments[1]), let seconds = Double(arguments[2]), seconds > 0
    else { fail("usage: screenshots.swift record <window ID> <seconds> <output.mov>") }
    do {
        try await record(window: id, seconds: seconds, to: URL(fileURLWithPath: arguments[3]))
    } catch {
        fail("couldn't record the window: \(error.localizedDescription)")
    }
case ("compose", 3):
    let shots = URL(fileURLWithPath: arguments[1], isDirectory: true)
    let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let shot = { (name: String) in load(shots.appending(path: "\(name).png")) }
    composeHero(overview: shot("overview"), panel: shot("menu-bar"), to: output.appending(path: "hero.png"))
    for name in gallery {
        composeFramed(shot(name), to: output.appending(path: "\(name).png"))
    }
    let widgets = ["widget-light", "widget-light-medium", "widget-scenes"]
    if widgets.allSatisfy({ FileManager.default.fileExists(atPath: shots.appending(path: "\($0).png").path) }) {
        composeWidgets(
            small: shot(widgets[0]), medium: shot(widgets[1]), scenes: shot(widgets[2]),
            to: output.appending(path: "widgets.png"))
    }
default:
    fail(
        "usage: screenshots.swift window <pid> [title] | widget <kind> <small|medium> | icon <app> <output>"
            + " | record <window ID> <seconds> <output.mov> | compose <shots> <output>")
}
