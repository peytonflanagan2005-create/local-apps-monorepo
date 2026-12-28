import AppKit
import Combine
import SidebarCore
import SwiftUI

@main
@MainActor
final class SidebarLocalAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var coordinator: BarCoordinator?
    private var store: SidebarStore?
    private var statusItem: NSStatusItem?
    private var lowerRaiseItem: NSMenuItem?
    private var autoHideItem: NSMenuItem?
    private var cancellables = Set<AnyCancellable>()

    static func main() {
        let app = NSApplication.shared
        let delegate = SidebarLocalAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = SidebarStore()
        self.store = store
        let coord = BarCoordinator(store: store)
        self.coordinator = coord
        coord.start()
        setupStatusBarItem(store: store)

        store.$state
            .map(\.settings.showIconInMenuBar)
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] show in
                guard let self else { return }
                if show {
                    if self.statusItem == nil, let store = self.store {
                        self.setupStatusBarItem(store: store)
                    }
                    self.statusItem?.isVisible = true
                } else {
                    if let item = self.statusItem {
                        NSStatusBar.system.removeStatusItem(item)
                        self.statusItem = nil
                    }
                }
            }
            .store(in: &cancellables)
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
        if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let img = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "SidebarLocal")
        img?.isTemplate = true
        item.button?.image = img
        item.isVisible = true

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        func makeItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
            mi.target = self
            mi.isEnabled = true
            return mi
        }

        menu.addItem(makeItem("Settings...", action: #selector(openSettings), key: ","))
        let lrItem = makeItem("Lower / Raise Sidebar", action: #selector(toggleLowerRaise))
        self.lowerRaiseItem = lrItem
        menu.addItem(lrItem)

        let ahItem = makeItem("Auto-Hide Like Dock", action: #selector(toggleDockAutoHide))
        self.autoHideItem = ahItem
        menu.addItem(ahItem)

        menu.addItem(makeItem("Check & Install Updates Now", action: #selector(checkUpdatesNow), key: "u"))
        menu.addItem(makeItem("Window Switcher", action: #selector(openSwitcher), key: "w"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeItem("Snap Left Half", action: #selector(snapLeft)))
        menu.addItem(makeItem("Snap Right Half", action: #selector(snapRight)))
        menu.addItem(makeItem("Maximize Window", action: #selector(snapMax)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeItem("Quit SidebarLocal", action: #selector(quitApp), key: "q"))

        item.menu = menu
        self.statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        let autoHideOn = store?.state.sharedStyle.autoHideMode == .always
        autoHideItem?.state = autoHideOn ? .on : .off
        let isHidden = coordinator?.isAnyBarHidden() ?? false
        lowerRaiseItem?.title = isHidden ? "Raise Sidebar" : "Lower Sidebar"
    }

    @objc func openSettings() { coordinator?.openSettings() }
    @objc func toggleLowerRaise() { coordinator?.toggleLowerRaise() }
    @objc func toggleDockAutoHide() { coordinator?.toggleAutoHideMode() }
    @objc func checkUpdatesNow() {
        Task {
            await GitHubReleaseUpdaterService.shared.checkForUpdates(autoInstall: true)
        }
    }
    @objc func openSwitcher() { coordinator?.toggleWindowSwitcher() }
    @objc func snapLeft() { WindowSnapService.shared.snapFrontmostWindow(to: .leftHalf) }
    @objc func snapRight() { WindowSnapService.shared.snapFrontmostWindow(to: .rightHalf) }
    @objc func snapMax() { WindowSnapService.shared.snapFrontmostWindow(to: .maximize) }
    @objc func quitApp() { NSApp.terminate(nil) }
}
