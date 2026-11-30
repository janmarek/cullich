// Saves a PNG of one app's main window, even when other windows cover it:
//
//   swift scripts/screenshot-window.swift <pid> <out.png>
//
// For Claude Code testing the app (see .claude/skills/run-app). Plain `screencapture` grabs the whole
// screen, and `screencapture -l <window id>` needs Accessibility permission to find the window id;
// ScreenCaptureKit needs only Screen Recording permission for the terminal.
import AppKit
import ScreenCaptureKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let pid = pid_t(arguments[1]) else {
    print("usage: swift scripts/screenshot-window.swift <pid> <out.png>")
    exit(2)
}
let output = URL(fileURLWithPath: arguments[2])

// ScreenCaptureKit needs a connection to the window server, which NSApplication sets up.
_ = NSApplication.shared

let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
// The app also owns hidden, 30 pt tall windows; capturing one of them fails.
let windows = content.windows.filter {
    $0.owningApplication?.processID == pid && $0.isOnScreen && $0.frame.height > 200
}
guard let window = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
    print("no visible window for pid \(pid)")
    exit(1)
}

let configuration = SCStreamConfiguration()
let scale = NSScreen.main?.backingScaleFactor ?? 2
configuration.width = Int(window.frame.width * scale)
configuration.height = Int(window.frame.height * scale)
configuration.showsCursor = false

// The explicit `CGImage` type picks the right overload of captureImage.
let image: CGImage = try await SCScreenshotManager.captureImage(
    contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration)
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
try png.write(to: output)
print("saved \(output.path) (\(image.width)×\(image.height))")
