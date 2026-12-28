import AppKit
import SidebarCore
import SwiftUI

@main
@MainActor
final class SidebarLocalAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: BarCoordinator?
    private var statusItem: NSStatusItem?

    static func main() {
        let app = NSApplication.shared
        let delegate = SidebarLocalAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = SidebarStore()
        let coord = BarCoordinator(store: store)
        self.coordinator = coord
        coord.start()
        setupStatusBarItem(store: store)
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.shutdown()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "sidebarlocal" || url.scheme == "sidebar" {
            if url.host == "settings" {
                coordinator?.openSettings()
            } else if url.host == "switcher" {
                coordinator?.toggleWindowSwitcher()
            } else if url.host == "update" {
                checkUpdatesNow()
            }
        }
    }

    private func setupStatusBarItem(store: SidebarStore) {
        guard store.state.settings.showIconInMenuBar else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "SidebarLocal")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Lower / Raise Sidebar", action: #selector(toggleLowerRaise), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Toggle Auto-Hide Like Dock", action: #selector(toggleDockAutoHide), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Check & Install Updates Now", action: #selector(checkUpdatesNow), keyEquivalent: "u"))
        menu.addItem(NSMenuItem(title: "Window Switcher", action: #selector(openSwitcher), keyEquivalent: "w"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Snap Left Half", action: #selector(snapLeft), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Snap Right Half", action: #selector(snapRight), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Maximize Window", action: #selector(snapMax), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit SidebarLocal", action: #selector(quitApp), keyEquivalent: "q"))
        item.menu = menu
        self.statusItem = item
    }

    @objc private func openSettings() { coordinator?.openSettings() }
    @objc private func toggleLowerRaise() { coordinator?.toggleLowerRaise() }
    @objc private func toggleDockAutoHide() { coordinator?.toggleAutoHideMode() }
    @objc private func checkUpdatesNow() {
        Task {
            await GitHubReleaseUpdaterService.shared.checkForUpdates(autoInstall: true)
        }
    }
    @objc private func openSwitcher() { coordinator?.toggleWindowSwitcher() }
    @objc private func snapLeft() { WindowSnapService.shared.snapFrontmostWindow(to: .leftHalf) }
    @objc private func snapRight() { WindowSnapService.shared.snapFrontmostWindow(to: .rightHalf) }
    @objc private func snapMax() { WindowSnapService.shared.snapFrontmostWindow(to: .maximize) }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
