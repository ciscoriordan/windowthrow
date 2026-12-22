import AppKit
import ApplicationServices

@MainActor
final class WindowManager {
    struct Target {
        let app: NSRunningApplication
        let element: AXUIElement
        let name: String
    }

    struct Display {
        let screen: NSScreen
        let full: CGRect
        let visible: CGRect

        static func current() -> [Self] {
            guard let primary = NSScreen.screens.first else { return [] }
            return NSScreen.screens.map { screen in
                func fromAppKit(_ frame: CGRect) -> CGRect {
                    CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY,
                           width: frame.width, height: frame.height)
                }
                return Display(screen: screen, full: fromAppKit(screen.frame), visible: fromAppKit(screen.visibleFrame))
            }
        }

        func appKitFrame(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: screen.frame.maxY + full.minY - frame.maxY,
                   width: frame.width, height: frame.height)
        }
    }

    enum Failure: LocalizedError {
        case permission, noWindow, noDisplay, fullScreen, cannotMove, cannotMinimize, nothingToUndo

        var errorDescription: String? {
            switch self {
            case .permission:
                "Allow WindowThrow in System Settings → Privacy & Security → Accessibility."
            case .noWindow: "Select an app window and try again."
            case .noDisplay: "WindowThrow couldn’t find a display for this window."
            case .fullScreen: "Exit macOS full screen before moving this window."
            case .cannotMove: "This app didn’t allow WindowThrow to move or resize its window."
            case .cannotMinimize: "This app didn’t allow WindowThrow to minimize its window."
            case .nothingToUndo: "There’s no previous placement for this window."
            }
        }
    }

    private struct History {
        let target: Target
        var frames: [CGRect]
    }
    private var history: [History] = []
    private var previousApp: NSRunningApplication?
    private var lastShortcut: (id: UUID, target: Target, frame: CGRect)?
    private var animation: Task<Void, Never>?
    private var completeAnimation: (() -> Void)?
    var onPlacementError: ((Error) -> Void)?

    var isTrusted: Bool { AXIsProcessTrusted() }

    func remember(_ app: NSRunningApplication?) {
        if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           app.activationPolicy == .regular {
            previousApp = app
        }
    }

    func target() throws -> Target {
        guard isTrusted else { throw Failure.permission }
        remember(NSWorkspace.shared.frontmostApplication)
        guard let app = previousApp, !app.isTerminated else { throw Failure.noWindow }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        guard let window = Self.attribute(root, kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { throw Failure.noWindow }
        let element = window as! AXUIElement
        guard !Self.flag(element, "AXFullScreen") else { throw Failure.fullScreen }
        guard !Self.flag(element, kAXMinimizedAttribute), frame(of: element) != nil else { throw Failure.noWindow }
        return Self.target(app: app, element: element)
    }


    func dragTarget(at point: CGPoint) -> (Target, CGRect)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        let window: AXUIElement
        if Self.attribute(hit, kAXRoleAttribute) as? String == kAXWindowRole {
            window = hit
        } else if let element = Self.attribute(hit, kAXWindowAttribute),
                  CFGetTypeID(element) == AXUIElementGetTypeID() {
            window = element as! AXUIElement
        } else {
            return nil
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
              !Self.flag(window, "AXFullScreen"), !Self.flag(window, kAXMinimizedAttribute),
              let frame = frame(of: window), frame.contains(point) else { return nil }
        return (Self.target(app: app, element: window), frame)
    }

    private static func target(app: NSRunningApplication, element: AXUIElement) -> Target {
        let name = Self.attribute(element, kAXTitleAttribute) as? String
        return Target(app: app, element: element, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? app.localizedName ?? "Front window")
    }

    func display(for target: Target) throws -> Display {
        let frame = try currentFrame(target)
        return try display(for: frame, among: Display.current())
    }

    private func display(for frame: CGRect, among displays: [Display]) throws -> Display {
        if let best = displays.max(by: { overlap($0.full, frame) < overlap($1.full, frame) }),
           overlap(best.full, frame) > 0 { return best }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let nearest = displays.min(by: {
            hypot($0.full.midX - center.x, $0.full.midY - center.y)
                < hypot($1.full.midX - center.x, $1.full.midY - center.y)
        }) else { throw Failure.noDisplay }
        return nearest
    }

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let area = a.intersection(b)
        return area.isNull ? 0 : area.width * area.height
    }

    func execute(_ command: Command, on target: Target, margins: WindowMargins,
                 animate: Bool, cyclingShortcut: UUID?,
                 dragDestination: (display: Display, beforeDrag: CGRect)? = nil) throws {
        finishAnimation()
        let priorShortcut = lastShortcut
        lastShortcut = nil
        if command == .minimize {
            guard AXUIElementSetAttributeValue(target.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
            else { throw Failure.cannotMinimize }
            return
        }
        guard command != .grid else { return }
        let original = try currentFrame(target)
        let index = history.firstIndex {
            Self.sameWindow($0.target, target)
        }
        let displays = Display.current().sorted {
            ($0.full.midX, $0.full.midY) < ($1.full.midX, $1.full.midY)
        }
        let screen = try display(for: original, among: displays)
        let visible = screen.visible
        if command == .undo {
            guard let index, let prior = history[index].frames.last else { throw Failure.nothingToUndo }
            let destination = try display(for: prior, among: displays)
            let restore = overlap(destination.full, prior) > 0 ? prior : Self.clamp(prior, inside: destination.visible)
            try move(target, from: original, to: restore, animate: animate && screen.screen == destination.screen,
                     undoing: true) { manager in
                manager.history[index].frames.removeLast()
                if manager.history[index].frames.isEmpty { manager.history.remove(at: index) }
            }
            return
        }

        let desired: CGRect
        var shortcutID: UUID?
        var animateMove = animate
        let repeatPlacement = cyclingShortcut != nil && priorShortcut.map {
            $0.id == cyclingShortcut && $0.frame == original && Self.sameWindow($0.target, target)
        } == true
        let region: Region?
        switch command {
        case .place(let placement): region = placement.region
        case .custom(let selection): region = selection
        default: region = nil
        }
        if let region {
            let destination = dragDestination?.display
                ?? (repeatPlacement ? Self.display(after: screen, by: 1, among: displays) : screen)
            desired = region.frame(in: destination.visible, margins: margins)
            shortcutID = cyclingShortcut
            animateMove = animate && screen.screen == destination.screen
        } else if command == .center {
            let width = min(original.width, visible.width)
            let height = min(original.height, visible.height)
            desired = CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                             width: width, height: height).integral
        } else if command == .nextDisplay || command == .previousDisplay {
            guard displays.count > 1 else { return }
            let step = command == .nextDisplay ? 1 : -1
            let next = Self.display(after: screen, by: step, among: displays).visible
            let origin = CGPoint(
                x: next.minX + (original.minX - visible.minX) / visible.width * next.width,
                y: next.minY + (original.minY - visible.minY) / visible.height * next.height
            )
            desired = Self.clamp(CGRect(origin: origin, size: original.size), inside: next).integral
            animateMove = false
        } else {
            return
        }
        try move(target, from: original, to: desired, animate: animateMove) { manager in
            guard let final = try? manager.currentFrame(target) else { return }
            if let shortcutID { manager.lastShortcut = (shortcutID, target, final) }
            let previous = dragDestination?.beforeDrag ?? original
            if final != previous { manager.recordMove(of: target, from: previous, historyIndex: index) }
        }
    }

    private static func sameWindow(_ first: Target, _ second: Target) -> Bool {
        guard first.app.processIdentifier == second.app.processIdentifier else { return false }
        return CFEqual(first.element, second.element)
    }

    private static func display(after source: Display, by step: Int, among displays: [Display]) -> Display {
        guard let index = displays.firstIndex(where: { $0.screen == source.screen }) else { return source }
        return displays[(index + step + displays.count) % displays.count]
    }

    private func recordMove(of target: Target, from original: CGRect, historyIndex index: Int?) {
        var entry = index.map { history.remove(at: $0) } ?? History(target: target, frames: [])
        entry.frames.append(original)
        if entry.frames.count > 20 { entry.frames.removeFirst() }
        history.removeAll { $0.target.app.isTerminated }
        history.append(entry)
        if history.count > 64 { history.removeFirst() }
    }

    private func move(_ target: Target, from original: CGRect, to desired: CGRect,
                      animate: Bool, undoing: Bool = false,
                      completed: @escaping (WindowManager) -> Void) throws {
        if desired == original {
            completed(self)
            return
        }
        guard animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            try setFrame(desired, target: target, original: original)
            completed(self)
            return
        }

        completeAnimation = { [weak self] in
            guard let self else { return }
            do {
                let current = try self.currentFrame(target)
                if current != desired { try self.setFrame(desired, target: target, original: current) }
            } catch {
                guard let final = self.frame(of: target.element), final != original else {
                    self.onPlacementError?(error)
                    return
                }
            }
            completed(self)
        }
        animation = Task { [weak self] in
            for step in 1...5 {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                guard let self, let current = try? self.currentFrame(target) else { break }
                let fraction = 1 - pow(1 - Double(step) / 6, 3)
                let intermediate = CGRect(
                    x: original.minX + (desired.minX - original.minX) * fraction,
                    y: original.minY + (desired.minY - original.minY) * fraction,
                    width: original.width + (desired.width - original.width) * fraction,
                    height: original.height + (desired.height - original.height) * fraction
                ).integral
                if intermediate != current { try? self.setFrame(intermediate, target: target, original: current) }
            }
            self?.finishAnimation()
        }
    }


    private func finishAnimation() {
        animation?.cancel()
        animation = nil
        let complete = completeAnimation
        completeAnimation = nil
        complete?()
    }

    private static func clamp(_ frame: CGRect, inside bounds: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, bounds.width), height: min(frame.height, bounds.height))
        let origin = CGPoint(x: min(max(frame.minX, bounds.minX), bounds.maxX - size.width),
                             y: min(max(frame.minY, bounds.minY), bounds.maxY - size.height))
        return CGRect(origin: origin, size: size)
    }

    func currentFrame(_ target: Target) throws -> CGRect {
        guard let frame = frame(of: target.element) else { throw Failure.noWindow }
        return frame
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard let point = Self.attribute(element, kAXPositionAttribute),
              let dimensions = Self.attribute(element, kAXSizeAttribute),
              CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(dimensions) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(point as! AXValue, .cgPoint, &origin),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func setFrame(_ frame: CGRect, target: Target, original: CGRect) throws {
        let element = target.element
        var origin = frame.origin
        var size = frame.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size)
        else { throw Failure.cannotMove }

        func setPosition() -> Bool {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, positionValue) == .success
        }
        func setSize() -> Bool {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue) == .success
        }
        let moving = frame.origin != original.origin
        let resizing = frame.size != original.size
        // Reposition before and after resizing, since some apps constrain size to their current display.
        if moving && resizing { _ = setPosition() }
        let resized = !resizing || setSize()
        let positioned = !moving || setPosition()
        guard positioned || resized, let actual = self.frame(of: element), actual != original
        else { throw Failure.cannotMove }
    }

    nonisolated private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
    }

    private static func flag(_ element: AXUIElement, _ key: String) -> Bool {
        attribute(element, key) as? Bool ?? false
    }
}
