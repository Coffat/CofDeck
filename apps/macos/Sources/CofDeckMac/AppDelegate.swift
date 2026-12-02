import AppKit
import SwiftUI

@MainActor
final class CompanionAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var window: NSWindow?

    private var coordinator: CofDeckCoordinator?
    private let navigation = CompanionNavigationState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let coordinator = CofDeckCoordinator()
        self.coordinator = coordinator

        setupStatusItem()

        coordinator.onClientCountChange = { [weak self] count in
            self?.statusItem?.button?.image = KofiMenuBarIcon.image(connected: count > 0)
        }

        Task {
            await coordinator.startServerIfNeeded()
        }

        // Open Companion Window on initial launch when packaged as a .app bundle
        if Bundle.main.bundleIdentifier != nil {
            showCompanionWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showCompanionWindow()
        }
        return true
    }

    // MARK: - Status Bar Setup

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = KofiMenuBarIcon.image(connected: false)
            button.imagePosition = .imageOnly
            button.toolTip = "CofDeck Companion"
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(relativeTo: sender)
            return
        }

        if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            closePopover()
            showContextMenu(from: sender)
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    // MARK: - Minimal Right-Click Context Menu

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open CofDeck", action: #selector(menuOpenWindow), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        let pairItem = NSMenuItem(title: "Start Pairing", action: #selector(menuStartPairing), keyEquivalent: "p")
        pairItem.target = self
        menu.addItem(pairItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit CofDeck", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuOpenWindow() {
        showCompanionWindow()
    }

    @objc private func menuStartPairing() {
        coordinator?.startPairing()
        showCompanionWindow(tab: .connection)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Lazy Popover Lifecycle

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }

        guard let coordinator else { return }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self

        let rootView = MenuBarPopoverView(
            coordinator: coordinator,
            onOpenWindow: { [weak self] in
                self?.closePopover()
                self?.showCompanionWindow()
            },
            onPairPhone: { [weak self] in
                self?.closePopover()
                self?.coordinator?.startPairing()
                self?.showCompanionWindow(tab: .connection)
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        pop.contentViewController = NSHostingController(rootView: rootView)
        self.popover = pop

        coordinator.setPopoverVisible(true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        pop.contentViewController?.view.window?.makeKey()
    }

    private func closePopover() {
        if let popover, popover.isShown {
            popover.performClose(nil)
        } else {
            popover?.contentViewController = nil
            popover = nil
            coordinator?.setPopoverVisible(false)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover?.contentViewController = nil
        popover = nil
        coordinator?.setPopoverVisible(false)
    }

    // MARK: - Lazy Companion Window Lifecycle

    func showCompanionWindow(tab: CompanionTab? = nil) {
        guard let coordinator else { return }
        if let tab {
            navigation.selectedTab = tab
        }

        if window == nil {
            let rootView = CompanionWindowView(coordinator: coordinator, navigation: navigation)
            let hosting = NSHostingController(rootView: rootView)

            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 880, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.minSize = NSSize(width: 760, height: 520)
            win.title = "CofDeck Companion"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.isReleasedWhenClosed = false
            win.contentViewController = hosting
            win.delegate = self
            win.center()
            self.window = win
        }

        NSApp.setActivationPolicy(.regular)
        coordinator.setWindowVisible(true)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window?.delegate = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
        coordinator?.setWindowVisible(false)
    }
}

@main
enum CofDeckMac {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = CompanionAppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        application.run()
    }
}
