import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@main
struct MosaicApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let controller = MosaicController()
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class MosaicController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, NSToolbarDelegate, ObservableObject {
    private static let settingsSectionKey = "mosaic.settingsSection"
    private let preferences = Preferences()
    private let manager = WindowManager()
    private lazy var dragSnap = DragSnapMonitor(manager: manager)
    private let hotkeys = HotKeys()
    private let trackpad = TrackpadService.shared
    @Published private(set) var deviceCount: Int?

    @Published private(set) var trusted = false
    @Published private(set) var failedKeys: Set<UUID> = []
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?
    @Published private(set) var settingsSection = SettingsView.Section(
        rawValue: UserDefaults.standard.string(forKey: MosaicController.settingsSectionKey) ?? ""
    ) ?? .general

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var settings: NSWindow?
    private struct OpenGrid {
        let panel: GridPanel
        let selection: GridSelection
        var target: WindowManager.Target
        var display: WindowManager.Display
    }
    private var grid: OpenGrid?
    private var focusObserver: NSObjectProtocol?
    private var permissionTimer: Timer?
    private var recording = false

    private lazy var outline: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.setAccessibilityElement(false)
        panel.contentView = NSHostingView(rootView: RoundedRectangle(cornerRadius: 12)
            .fill(Color.accentColor.opacity(0.19))
            .strokeBorder(Color.accentColor, lineWidth: 2))
        return panel
    }()

    private var feedback: NSPanel?
    private var feedbackTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let statusImage = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "WindowThrow")
        statusImage?.isTemplate = true
        statusItem?.button?.image = statusImage
        statusItem?.button?.toolTip = "WindowThrow Window Management"
        statusItem?.menu = menu
        menu.delegate = self
        updateMenuBarVisibility()

        manager.remember(NSWorkspace.shared.frontmostApplication)
        focusObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.manager.remember(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
        }
        hotkeys.onShortcut = { [weak self] binding in self?.invoke(binding.command, shortcut: binding.id) }
        trackpad.onCommand = { [weak self] command in self?.invoke(command) }
        trackpad.onDevices = { [weak self] count in
            guard let self, self.deviceCount != count else { return }
            self.deviceCount = count
        }
        dragSnap.onPreview = { [weak self] destination in self?.showDragPreview(destination) }
        dragSnap.onDrop = { [weak self] target, original, destination in
            self?.snapDraggedWindow(target, from: original, to: destination)
        }
        manager.onPlacementError = { [weak self] error in self?.showFeedback(error.localizedDescription) }
        applyPreferences()
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPermissions()
                if self?.settings?.isVisible == true { self?.refreshLoginStatus() }
            }
        }
        if !UserDefaults.standard.bool(forKey: "mosaic.didLaunch") {
            UserDefaults.standard.set(true, forKey: "mosaic.didLaunch")
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeys.stop()
        trackpad.stop()
        dragSnap.setEnabled(false)
        permissionTimer?.invalidate()
        if let focusObserver { NSWorkspace.shared.notificationCenter.removeObserver(focusObserver) }
    }

    func applyPreferences() {
        let bindings = preferences.data.bindings.filter(\.isSupported)
        if !recording { failedKeys = hotkeys.replace(with: bindings) }
        trackpad.configure(bindings, enabled: preferences.data.gesturesEnabled)
    }

    func setRecording(_ enabled: Bool) {
        recording = enabled
        if enabled {
            hotkeys.clear()
        } else {
            failedKeys = hotkeys.replace(with: preferences.data.bindings.filter(\.isSupported))
        }
    }

    func updateMenuBarVisibility() {
        statusItem?.isVisible = preferences.data.showMenuBarIcon
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        refreshLoginStatus()
    }

    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    private func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        if status != loginStatus { loginStatus = status }
    }

    private func refreshPermissions() {
        let status = manager.isTrusted
        if status != trusted { trusted = status }
        updateDragSnapping()
    }

    func updateDragSnapping() {
        dragSnap.distances = preferences.data.dragSnapDistances
        dragSnap.setEnabled(trusted && preferences.data.snapOnDrag)
    }

    func requestWindowPlacement() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func installMainMenu() {
        let main = NSMenu()
        func append(_ submenu: NSMenu) {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }

        let application = NSMenu(title: "WindowThrow")
        application.addItem(menuItem("About WindowThrow", action: #selector(showAbout)))
        application.addItem(.separator())
        application.addItem(menuItem("Settings…", action: #selector(showSettings), key: ","))
        application.addItem(.separator())
        application.addItem(menuItem("Quit WindowThrow", action: #selector(quit), key: "q"))
        append(application)

        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        append(file)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        append(edit)
        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add("Placement Grid…", symbol: "rectangle.split.2x2", action: #selector(openGrid))
        add("Left Half", symbol: "rectangle.lefthalf.filled", action: #selector(left))
        add("Right Half", symbol: "rectangle.righthalf.filled", action: #selector(right))
        add("Fill Display", symbol: "rectangle.inset.filled", action: #selector(fill))
        add("Undo Last Move", symbol: "arrow.uturn.backward", action: #selector(undo))
        menu.addItem(.separator())
        add("Settings…", symbol: "gearshape", action: #selector(showSettings), key: ",")
        if !trusted {
            add("Allow Accessibility…", symbol: "hand.raised", action: #selector(openPlacementSetup))
        }
        add("About WindowThrow", symbol: "info.circle", action: #selector(showAbout))
        add("Privacy Policy", symbol: "lock.shield", action: #selector(openPrivacyPolicy))
        add("Quit WindowThrow", symbol: nil, action: #selector(quit), key: "q")
    }

    private func add(_ title: String, symbol: String?, action: Selector, key: String = "") {
        menu.addItem(menuItem(title, action: action, key: key, symbol: symbol))
    }

    private func menuItem(_ title: String, action: Selector, key: String = "", symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    @objc private func openGrid() { invoke(.grid) }
    @objc private func left() { invoke(.place(.left)) }
    @objc private func right() { invoke(.place(.right)) }
    @objc private func fill() { invoke(.place(.fill)) }
    @objc private func undo() { invoke(.undo) }
    @objc private func openPlacementSetup() { requestWindowPlacement() }
    @objc private func openPrivacyPolicy() {
        if let url = URL(string: "https://windowthrow.com/privacy.html") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func showSettings() {
        closeGrid()
        refreshLoginStatus()
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 810, height: 500),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.title = settingsSection.rawValue
            window.contentView = NSHostingView(rootView: SettingsView(preferences: preferences, app: self))
            window.contentMinSize = NSSize(width: 750, height: 450)
            let toolbar = NSToolbar(identifier: "WindowThrow.Settings")
            toolbar.delegate = self
            toolbar.displayMode = .iconAndLabel
            toolbar.allowsUserCustomization = false
            window.toolbarStyle = .preference
            window.toolbar = toolbar
            toolbar.selectedItemIdentifier = settingsSection.toolbarIdentifier
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            window.center()
            settings = window
        }
        manager.remember(NSWorkspace.shared.frontmostApplication)
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsView.Section.allCases.map(\.toolbarIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let section = SettingsView.Section.allCases.first(where: { $0.toolbarIdentifier == identifier }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = section.rawValue
        item.paletteLabel = section.rawValue
        item.image = NSImage(systemSymbolName: section.icon, accessibilityDescription: section.rawValue)
        item.target = self
        item.action = #selector(selectSettingsSection(_:))
        return item
    }

    @objc private func selectSettingsSection(_ sender: NSToolbarItem) {
        guard let section = SettingsView.Section.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier }) else { return }
        settingsSection = section
        settings?.title = section.rawValue
        settings?.toolbar?.selectedItemIdentifier = section.toolbarIdentifier
        UserDefaults.standard.set(section.rawValue, forKey: Self.settingsSectionKey)
    }

    private func invoke(_ command: Command, shortcut: UUID? = nil, target: WindowManager.Target? = nil) {
        guard !recording, settings?.attachedSheet == nil else { return }
        dragSnap.cancel()
        if command == .grid, grid != nil {
            closeGrid()
            return
        }
        do {
            let options = preferences.data
            let target = try target ?? (options.keepGridOpen ? nil : grid?.target) ?? manager.target()
            if command == .grid {
                try showGrid(for: target)
            } else {
                if !options.keepGridOpen { closeGrid() }
                try manager.execute(command, on: target, margins: options.margins, animate: options.animatePlacement,
                                    cyclingShortcut: options.cycleDisplays ? shortcut : nil)
                if let panel = grid?.panel { refreshGrid(panel) }
            }
        } catch {
            showFeedback(error.localizedDescription)
            if !manager.isTrusted { showSettings() }
        }
    }

    private func snapDraggedWindow(_ target: WindowManager.Target, from original: CGRect,
                                   to destination: DragSnapMonitor.Destination) {
        let options = preferences.data
        guard !recording, settings?.attachedSheet == nil, trusted, options.snapOnDrag else { return }
        do {
            if !options.keepGridOpen { closeGrid() }
            try manager.execute(.custom(destination.region), on: target, margins: options.margins,
                                animate: options.animatePlacement, cyclingShortcut: nil,
                                dragDestination: (destination.display, original))
            if let panel = grid?.panel { refreshGrid(panel) }
        } catch {
            showFeedback(error.localizedDescription)
        }
    }

    private func showGrid(for target: WindowManager.Target) throws {
        let display = try manager.display(for: target)
        let selection = GridSelection(size: preferences.data.openingGrid, windowName: target.name,
                                      displayName: display.screen.localizedName)
        let panel = GridPanel(contentRect: NSRect(x: 0, y: 0, width: 386, height: 322),
                              styleMask: [.titled, .closable, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        panel.title = "Placement Grid"
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.onKey = { [weak self] event in
            guard let self else { return false }
            return self.handleGridKey(event, selection: selection)
        }
        panel.contentView = NSHostingView(rootView: PlacementView(
            selection: selection,
            onPlace: { [weak self] in self?.invoke(.custom(selection.region)) },
            onPreview: { [weak self] in self?.updateOutline() },
            onResize: { [weak self] size in self?.resizeGrid(to: size) }))
        centerGrid(panel, on: display)
        grid = OpenGrid(panel: panel, selection: selection, target: target, display: display)
        panel.makeKeyAndOrderFront(nil)
        updateOutline()
    }

    private func handleGridKey(_ event: NSEvent, selection: GridSelection) -> Bool {
        let modifiers = Modifiers(event.modifierFlags)
        if event.type == .flagsChanged {
            guard [kVK_Option, kVK_RightOption].contains(Int(event.keyCode)), modifiers == .option else { return false }
            selection.togglePrecision()
            return true
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            closeGrid()
            return true
        case kVK_ANSI_W where modifiers == .command:
            closeGrid()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            invoke(.custom(selection.region))
            return true
        default:
            if modifiers == .command || modifiers == [.command, .shift],
               let key = event.charactersIgnoringModifiers, ["+", "=", "-", "_"].contains(key) {
                var size = selection.baseSize
                let dimension: WritableKeyPath<GridSize, Int> = modifiers.contains(.shift) ? \.columns : \.rows
                let limits = GridSize.range
                let step = (key == "-" || key == "_") ? -1 : 1
                size[keyPath: dimension] = min(limits.upperBound, max(limits.lowerBound, size[keyPath: dimension] + step))
                resizeGrid(to: size)
                return true
            }
            return selection.handle(event)
        }
    }

    private func resizeGrid(to size: GridSize) {
        guard let grid, grid.selection.baseSize != size else { return }
        grid.selection.resize(to: size)
        preferences.data.lastGrid = size
    }

    private func centerGrid(_ panel: GridPanel, on display: WindowManager.Display) {
        let visible = display.screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2, y: visible.midY - panel.frame.height / 2))
    }

    private func refreshGrid(_ panel: GridPanel) {
        guard var open = grid, open.panel === panel else { return }
        guard let target = try? manager.target(), let display = try? manager.display(for: target) else {
            outline.orderOut(nil)
            return
        }
        if display.screen != open.display.screen { centerGrid(panel, on: display) }
        open.target = target
        open.display = display
        if open.selection.windowName != target.name { open.selection.windowName = target.name }
        if open.selection.displayName != display.screen.localizedName { open.selection.displayName = display.screen.localizedName }
        grid = open
        updateOutline()
    }

    private func updateOutline() {
        guard let grid, grid.panel.isKeyWindow, preferences.data.showPlacementPreview else {
            outline.orderOut(nil)
            return
        }
        showOutline(grid.selection.region, on: grid.display)
    }

    private func showDragPreview(_ destination: DragSnapMonitor.Destination?) {
        if let destination, preferences.data.showPlacementPreview {
            showOutline(destination.region, on: destination.display)
        } else {
            updateOutline()
        }
    }

    private func showOutline(_ region: Region, on display: WindowManager.Display) {
        let frame = display.appKitFrame(region.frame(in: display.visible, margins: preferences.data.margins))
        outline.setFrame(frame, display: true)
        outline.orderFrontRegardless()
    }

    private func closeGrid() {
        let panel = grid?.panel
        grid = nil
        outline.orderOut(nil)
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === grid?.panel else { return true }
        closeGrid()
        return false
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = notification.object as? GridPanel, panel === grid?.panel else { return }
        if preferences.data.keepGridOpen { outline.orderOut(nil) } else { closeGrid() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard preferences.data.keepGridOpen, let panel = notification.object as? GridPanel else { return }
        refreshGrid(panel)
    }

    private func showFeedback(_ message: String) {
        feedback?.orderOut(nil)
        feedbackTimer?.invalidate()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 392, height: 70),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = NSHostingView(rootView:
            Label(message, systemImage: "info.circle")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .background(.regularMaterial, in: .rect(cornerRadius: 12))
        )
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - panel.frame.width / 2,
                                        y: screen.visibleFrame.maxY - panel.frame.height - 18))
        }
        panel.orderFrontRegardless()
        feedback = panel
        feedbackTimer = Timer.scheduledTimer(withTimeInterval: 3.8, repeats: false) { _ in
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }
}
