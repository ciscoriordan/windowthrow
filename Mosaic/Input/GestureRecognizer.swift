import AppKit

struct TouchFrame {
    var fingers: Int
    var contacts: UInt64
    var center: CGPoint
    var radius: Double
    var timestamp: Double
    var modifiers: Modifiers
}

struct GestureRecognizer {
    private var anchor: TouchFrame?
    private var consumed = false
    private var releasing = false
    private var peakFingers = 0
    private var tapAllowed = true

    mutating func read(_ frame: TouchFrame, matching gestures: Set<Gesture>) -> Gesture? {
        if frame.fingers == 0 {
            defer {
                anchor = nil
                consumed = false
                releasing = false
                peakFingers = 0
                tapAllowed = true
            }
            guard let anchor, !consumed, tapAllowed, (0.045...0.28).contains(frame.timestamp - anchor.timestamp) else {
                return nil
            }
            let tap = Gesture(fingers: anchor.fingers, motion: .tap, modifiers: anchor.modifiers)
            return gestures.contains(tap) ? tap : nil
        }
        guard !consumed, !releasing else { return nil }
        if frame.fingers < peakFingers {
            releasing = true
            return nil
        }
        peakFingers = frame.fingers
        guard (2...5).contains(frame.fingers) else {
            anchor = nil
            if frame.fingers > 5 { consumed = true }
            return nil
        }
        func hasBinding() -> Bool {
            gestures.contains { $0.fingers == frame.fingers && $0.modifiers == frame.modifiers }
        }
        guard let anchor, anchor.contacts == frame.contacts, anchor.fingers == frame.fingers else {
            anchor = hasBinding() ? frame : nil
            tapAllowed = true
            return nil
        }

        let dx = frame.center.x - anchor.center.x
        let dy = frame.center.y - anchor.center.y
        let distance = hypot(dx, dy)
        let spread = frame.radius - anchor.radius
        let stationary = distance <= 0.027 && abs(spread) <= 0.020
        guard anchor.modifiers == frame.modifiers else {
            if stationary && tapAllowed {
                self.anchor = hasBinding() ? frame : nil
            } else {
                consumed = true
            }
            return nil
        }
        let motion: Motion
        if abs(spread) >= 0.042 && abs(spread) > distance * 0.70 {
            motion = spread > 0 ? .spread : .pinch
        } else if distance >= 0.085 {
            let octant = Int((atan2(dy, dx) / (.pi / 4)).rounded())
            motion = [.right, .upRight, .up, .upLeft, .left, .downLeft, .down, .downRight][(octant + 8) % 8]
        } else {
            // A small drag cannot turn into a tap, even if it returns to its starting point.
            if !stationary { tapAllowed = false }
            return nil
        }
        let gesture = Gesture(fingers: anchor.fingers, motion: motion, modifiers: anchor.modifiers)
        consumed = true
        return gestures.contains(gesture) ? gesture : nil
    }
}

@MainActor
final class TrackpadService {
    static let shared = TrackpadService()
    private var recognizers: [UInt64: GestureRecognizer] = [:]
    private var gestures: [Gesture: Command] = [:]
    private var shapes: Set<Gesture> = []
    private var timer: Timer?
    var onCommand: ((Command) -> Void)?
    var onDevices: ((Int?) -> Void)?

    func configure(_ bindings: [BindingRule], enabled: Bool) {
        gestures.removeAll()
        for binding in bindings {
            if case .trackpad(let gesture) = binding.trigger { gestures[gesture] = binding.command }
        }
        shapes = Set(gestures.keys)
        recognizers.removeAll()
        if enabled && !gestures.isEmpty {
            refresh()
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
                    MainActor.assumeIsolated { TrackpadService.shared.refresh() }
                }
            }
        } else {
            stop()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        MosaicStopTrackpads()
        recognizers.removeAll()
        onDevices?(nil)
    }

    private func refresh() {
        let count = MosaicRefreshTrackpads { device, fingers, contacts, x, y, radius, time in
            MainActor.assumeIsolated {
                TrackpadService.shared.receive(
                    device: device, frame: TouchFrame(fingers: Int(fingers), contacts: contacts,
                    center: CGPoint(x: x, y: y), radius: radius, timestamp: time,
                    modifiers: Modifiers(NSEvent.modifierFlags)))
            }
        }
        onDevices?(Int(count))
    }

    private func receive(device: UInt64, frame: TouchFrame) {
        var recognizer = recognizers[device] ?? GestureRecognizer()
        let match = recognizer.read(frame, matching: shapes)
        recognizers[device] = frame.fingers == 0 ? nil : recognizer
        if let match, let command = gestures[match] { onCommand?(command) }
    }
}
