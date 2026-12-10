import AppKit
import SwiftUI
import CalBarCore

@main
@MainActor
final class CalBarAppDelegate: NSObject, NSApplicationDelegate {
    private var store: CalendarStore!
    private var menuBarController: MenuBarController!

    static func main() {
        let app = NSApplication.shared
        let delegate = CalBarAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let isDemo = args.contains("--demo")
        store = CalendarStore(demoMode: isDemo)

        if let screenshotIdx = args.firstIndex(of: "--screenshot"), screenshotIdx + 1 < args.count {
            let outputPath = args[screenshotIdx + 1]
            let darkMode = args.contains("--dark")
            renderPopoverScreenshot(to: outputPath, darkMode: darkMode)
            NSApplication.shared.terminate(nil)
            return
        }

        menuBarController = MenuBarController(store: store)

        // Automatically prompt for Apple Calendar access on first launch
        if !isDemo && store.authState == .notDetermined {
            Task {
                await store.requestCalendarAccess()
            }
        }
    }

    private func renderPopoverScreenshot(to path: String, darkMode: Bool) {
        let contentView = PopoverContentView(store: store) {}
            .preferredColorScheme(darkMode ? .dark : .light)

        let hosting = NSHostingView(rootView: contentView)
        let size = NSSize(width: NotionTheme.popoverWidth, height: NotionTheme.popoverMaxHeight)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: darkMode ? .darkAqua : .aqua)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = hosting.appearance
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
