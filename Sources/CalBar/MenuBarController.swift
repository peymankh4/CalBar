import AppKit
import SwiftUI
import Combine
import CalBarCore

@MainActor
final class MenuBarController: NSObject {
    private let store: CalendarStore
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var cancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var globalClickMonitor: Any?

    init(store: CalendarStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        setupPopover()
        setupStatusItem()
        bindStore()
    }

    deinit {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func setupPopover() {
        popover.contentSize = NSSize(width: NotionTheme.popoverWidth, height: NotionTheme.popoverMaxHeight)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: PopoverContentView(store: store) {
                NSApplication.shared.terminate(nil)
            }
        )
    }

    private func setupStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
        updateStatusButton(with: store.menuBarState)
    }

    private func bindStore() {
        store.$menuBarState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateStatusButton(with: state)
            }
            .store(in: &cancellables)
    }

    private func updateStatusButton(with state: MenuBarDisplayState) {
        guard let button = statusItem.button else { return }

        if state.text.isEmpty {
            let symbol = NSImage(systemSymbolName: "calendar", accessibilityDescription: "CalBar")
            symbol?.isTemplate = true
            button.image = symbol
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
        } else {
            if let dotColor = state.dotColor {
                let effectiveColor = state.isOngoing ? NSColor(rgb: .notionRed) : NSColor(rgb: dotColor)
                button.image = makeStatusDotImage(color: effectiveColor)
            } else {
                let symbol = NSImage(systemSymbolName: "calendar", accessibilityDescription: "CalBar")
                symbol?.isTemplate = true
                button.image = symbol
            }

            let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font
            ]
            button.attributedTitle = NSAttributedString(string: " \(state.text)", attributes: attrs)
            button.imagePosition = .imageLeading
        }

        if let active = state.activeEvent {
            button.toolTip = "\(active.title) (\(active.timeRangeString()))"
        } else {
            button.toolTip = "CalBar — No more events today"
        }
    }

    private func makeStatusDotImage(color: NSColor) -> NSImage {
        let size = NSSize(width: 9, height: 9)
        let image = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(ovalIn: inset)
            color.setFill()
            path.fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }

        if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showContextMenu(sender)
        } else {
            togglePopover(sender)
        }
    }

    func togglePopover(_ sender: AnyObject? = nil) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        store.refreshDerivedState()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    func closePopover() {
        popover.performClose(nil)
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func showContextMenu(_ sender: NSStatusBarButton) {
        closePopover()
        let menu = NSMenu()

        if let active = store.menuBarState.activeEvent, let link = active.meetingLink {
            let joinItem = NSMenuItem(
                title: "Join \(link.provider.displayName): \(MenuBarFormatter.truncate(active.title, maxLength: 24))",
                action: #selector(joinActiveMeeting),
                keyEquivalent: "j"
            )
            joinItem.target = self
            menu.addItem(joinItem)
            menu.addItem(.separator())
        }

        let refreshItem = NSMenuItem(title: "Refresh Calendars", action: #selector(refreshCalendars), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let openCalItem = NSMenuItem(title: "Open Apple Calendar", action: #selector(openAppleCalendar), keyEquivalent: "o")
        openCalItem.target = self
        menu.addItem(openCalItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit CalBar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func joinActiveMeeting() {
        store.joinActiveMeeting()
    }

    @objc private func refreshCalendars() {
        store.reloadEvents()
    }

    @objc private func openAppleCalendar() {
        store.openAppleCalendar()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
