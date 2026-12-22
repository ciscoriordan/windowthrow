import AppKit

struct DragSnapDistances: Codable, Equatable {
    enum Zone { case edge, corner }

    static let customRange = 1...300

    var automatic = true
    var edge = 56
    var corner = 144

    static func clamped(_ value: Int) -> Int {
        min(max(value, customRange.lowerBound), customRange.upperBound)
    }

    func resolved(on display: CGRect) -> (edge: CGFloat, corner: CGFloat) {
        let shortSide = min(display.width, display.height)
        if automatic {
            return (min(56, shortSide * 0.05), min(144, shortSide * 0.12))
        }
        let limit = Self.customLimit(on: display)
        return (min(CGFloat(Self.clamped(edge)), limit), min(CGFloat(Self.clamped(corner)), limit))
    }

    mutating func resize(_ zone: Zone, to distance: CGFloat, on display: CGRect) {
        if automatic {
            let original = resolved(on: display)
            edge = Self.clamped(Int(original.edge.rounded()))
            corner = Self.clamped(Int(original.corner.rounded()))
            automatic = false
        }
        let minimum = CGFloat(Self.customRange.lowerBound)
        let limit = max(minimum, Self.customLimit(on: display).rounded(.down))
        let value = Int(min(max(distance.rounded(), minimum), limit))
        switch zone {
        case .edge: edge = value
        case .corner: corner = value
        }
    }

    private static func customLimit(on display: CGRect) -> CGFloat {
        // Leave room for every edge placement, including thirds on small displays.
        min(CGFloat(customRange.upperBound), min(display.width, display.height) * 0.18)
    }
}

enum DragSnap {
    static func region(at pointer: CGPoint, on display: CGRect, distances: DragSnapDistances = .init()) -> Region? {
        guard display.contains(pointer) else { return nil }
        let left = pointer.x - display.minX
        let right = display.maxX - pointer.x
        let top = pointer.y - display.minY
        let bottom = display.maxY - pointer.y
        let sideDistance = min(left, right)
        let endDistance = min(top, bottom)
        let (edge, corner) = distances.resolved(on: display)

        if sideDistance <= corner, endDistance <= corner {
            switch (left < right, top < bottom) {
            case (true, true): return Placement.topLeft.region
            case (false, true): return Placement.topRight.region
            case (true, false): return Placement.bottomLeft.region
            case (false, false): return Placement.bottomRight.region
            }
        }
        guard min(sideDistance, endDistance) <= edge else { return nil }
        let portrait = display.height > display.width
        if endDistance <= sideDistance {
            if top < bottom { return Placement.fill.region }
            if portrait { return Placement.bottom.region }
            let placements: [Placement] = [.leftThird, .leftTwoThirds, .middleThird, .rightTwoThirds, .rightThird]
            let zone = min(placements.count - 1, Int(Double(placements.count) * left / display.width))
            return placements[zone].region
        }
        if portrait {
            let row = min(2, Int(3 * top / display.height))
            return Region(x: 0, y: Double(row) / 3, width: 1, height: 1.0 / 3)
        }
        return (left < right ? Placement.left : Placement.right).region
    }

    static func movedWindow(from start: CGRect, to current: CGRect, pointerStart: CGPoint, pointer: CGPoint) -> Bool {
        let dx = pointer.x - pointerStart.x
        let dy = pointer.y - pointerStart.y
        let pointerDistance = hypot(dx, dy)
        let windowX = current.minX - start.minX
        let windowY = current.minY - start.minY
        return current.size == start.size && pointerDistance >= 8
            && (dx * windowX + dy * windowY) / pointerDistance >= 8
    }
}

@MainActor
final class DragSnapMonitor {
    struct Destination {
        let display: WindowManager.Display
        let region: Region
    }

    private struct Drag {
        let target: WindowManager.Target
        let frame: CGRect
        let start: CGPoint
        var moved = false
        var lastCheck = -TimeInterval.infinity
    }

    var onPreview: ((Destination?) -> Void)?
    var onDrop: ((WindowManager.Target, CGRect, Destination) -> Void)?
    var distances = DragSnapDistances()
    private let manager: WindowManager
    private var monitor: Any?
    private var drag: Drag?
    private var preview: Destination?
    private var pendingDrop: Task<Void, Never>?

    init(manager: WindowManager) { self.manager = manager }

    func setEnabled(_ enabled: Bool) {
        if enabled, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
                [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
            }
        } else if !enabled, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            cancel()
        }
    }

    func cancel() {
        pendingDrop?.cancel()
        pendingDrop = nil
        drag = nil
        showPreview(nil)
    }

    private func handle(_ event: NSEvent) {
        guard let point = event.cgEvent?.location else {
            if event.type == .leftMouseUp { cancel() }
            return
        }
        if event.type == .leftMouseDown {
            cancel()
            if let (target, frame) = manager.dragTarget(at: point) {
                drag = Drag(target: target, frame: frame, start: point)
            }
            return
        }
        guard var drag else { return }
        let released = event.type == .leftMouseUp
        if !drag.moved, released || event.timestamp - drag.lastCheck >= 0.08,
           hypot(point.x - drag.start.x, point.y - drag.start.y) >= 8 {
            drag.lastCheck = event.timestamp
            if let frame = try? manager.currentFrame(drag.target) {
                drag.moved = DragSnap.movedWindow(from: drag.frame, to: frame, pointerStart: drag.start, pointer: point)
            }
        }
        let destination = drag.moved ? destination(at: point) : nil
        if released {
            self.drag = nil
            showPreview(nil)
            if let destination {
                // Let the app finish its native window drag before setting the position and size.
                pendingDrop = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                    self?.onDrop?(drag.target, drag.frame, destination)
                    self?.pendingDrop = nil
                }
            }
        } else {
            self.drag = drag
            showPreview(destination)
        }
    }

    private func destination(at point: CGPoint) -> Destination? {
        guard let display = WindowManager.Display.current().first(where: { $0.full.contains(point) }),
              let region = DragSnap.region(at: point, on: display.full, distances: distances) else { return nil }
        return Destination(display: display, region: region)
    }

    private func showPreview(_ destination: Destination?) {
        guard destination?.display.screen != preview?.display.screen || destination?.region != preview?.region else { return }
        preview = destination
        onPreview?(destination)
    }
}
