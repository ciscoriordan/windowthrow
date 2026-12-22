import Carbon.HIToolbox
import SwiftUI

struct InputPreview: View {
    let trigger: Trigger?
    let gestures: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch trigger {
            case .keyboard(let shortcut):
                KeyboardDiagram(shortcut: shortcut)
            case .trackpad(let gesture):
                TrackpadDiagram(gesture: gesture)
            case nil:
                if gestures {
                    TrackpadDiagram(gesture: nil)
                } else {
                    KeyboardDiagram(shortcut: nil)
                }
            }
            if let trigger {
                Text(trigger.spokenTitle)
                    .font(.callout.weight(.medium))
                    .accessibilityLabel(trigger.spokenTitle)
                    .lineLimit(2)
            } else {
                Text(gestures ? "No gesture selected" : "No shortcut selected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quinary, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary)
                .allowsHitTesting(false)
        }
    }
}

private struct KeyboardDiagram: View {
    private struct Key {
        var code: Int?
        var label: String
        var units: CGFloat
        var modifier: Modifiers?

        init(_ code: Int?, _ label: String, _ units: CGFloat = 1, modifier: Modifiers? = nil) {
            self.code = code
            self.label = label
            self.units = units
            self.modifier = modifier
        }
    }

    let shortcut: Shortcut?
    @Environment(\.colorScheme) private var colorScheme

    private static let arrows = [
        Key(kVK_LeftArrow, "←"),
        Key(kVK_UpArrow, "↑"),
        Key(kVK_DownArrow, "↓"),
        Key(kVK_RightArrow, "→")
    ]

    private static let rows: [[Key]] = [
        [Key(kVK_Escape, "⎋", 1.2), Key(kVK_F1, "F1"), Key(kVK_F2, "F2"), Key(kVK_F3, "F3"),
         Key(kVK_F4, "F4"), Key(kVK_F5, "F5"), Key(kVK_F6, "F6"), Key(kVK_F7, "F7"), Key(kVK_F8, "F8"),
         Key(kVK_F9, "F9"), Key(kVK_F10, "F10"), Key(kVK_F11, "F11"), Key(kVK_F12, "F12")],
        [Key(kVK_ANSI_Grave, "`"), Key(kVK_ANSI_1, "1"), Key(kVK_ANSI_2, "2"), Key(kVK_ANSI_3, "3"),
         Key(kVK_ANSI_4, "4"), Key(kVK_ANSI_5, "5"), Key(kVK_ANSI_6, "6"), Key(kVK_ANSI_7, "7"),
         Key(kVK_ANSI_8, "8"), Key(kVK_ANSI_9, "9"), Key(kVK_ANSI_0, "0"), Key(kVK_ANSI_Minus, "–"),
         Key(kVK_ANSI_Equal, "="), Key(kVK_Delete, "⌫", 1.5)],
        [Key(kVK_Tab, "⇥", 1.45), Key(kVK_ANSI_Q, "Q"), Key(kVK_ANSI_W, "W"), Key(kVK_ANSI_E, "E"),
         Key(kVK_ANSI_R, "R"), Key(kVK_ANSI_T, "T"), Key(kVK_ANSI_Y, "Y"), Key(kVK_ANSI_U, "U"),
         Key(kVK_ANSI_I, "I"), Key(kVK_ANSI_O, "O"), Key(kVK_ANSI_P, "P"), Key(kVK_ANSI_LeftBracket, "["),
         Key(kVK_ANSI_RightBracket, "]"), Key(kVK_ANSI_Backslash, "\\", 1.05)],
        [Key(kVK_CapsLock, "caps", 1.75), Key(kVK_ANSI_A, "A"), Key(kVK_ANSI_S, "S"), Key(kVK_ANSI_D, "D"),
         Key(kVK_ANSI_F, "F"), Key(kVK_ANSI_G, "G"), Key(kVK_ANSI_H, "H"), Key(kVK_ANSI_J, "J"),
         Key(kVK_ANSI_K, "K"), Key(kVK_ANSI_L, "L"), Key(kVK_ANSI_Semicolon, ";"),
         Key(kVK_ANSI_Quote, "'"), Key(kVK_Return, "↩", 1.75)],
        [Key(kVK_Shift, "⇧", 2.1, modifier: .shift), Key(kVK_ANSI_Z, "Z"), Key(kVK_ANSI_X, "X"),
         Key(kVK_ANSI_C, "C"), Key(kVK_ANSI_V, "V"), Key(kVK_ANSI_B, "B"), Key(kVK_ANSI_N, "N"),
         Key(kVK_ANSI_M, "M"), Key(kVK_ANSI_Comma, ","), Key(kVK_ANSI_Period, "."),
         Key(kVK_ANSI_Slash, "/"), Key(kVK_RightShift, "⇧", 2.4)]
    ]

    private static let bottom = [
        Key(kVK_Function, "fn"), Key(kVK_Control, "⌃", modifier: .control),
        Key(kVK_Option, "⌥", modifier: .option), Key(kVK_Command, "⌘", 1.2, modifier: .command),
        Key(kVK_Space, "", 4.9), Key(kVK_RightCommand, "⌘", 1.2), Key(kVK_RightOption, "⌥")
    ]

    private var extraKey: Shortcut? {
        guard let shortcut, !Self.rows.joined().contains(where: { $0.code == Int(shortcut.key) }),
              !(Self.bottom + Self.arrows).contains(where: { $0.code == Int(shortcut.key) })
        else { return nil }
        return shortcut
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            GeometryReader { geometry in
                let gap = 2.5
                let pitch = geometry.size.width / 14.5
                let height = (geometry.size.height - 5 * gap) / 6
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(Self.rows.indices, id: \.self) { index in
                        let row = Self.rows[index]
                        let scale = 14.5 / row.reduce(0) { $0 + $1.units }
                        HStack(spacing: 0) {
                            ForEach(row.indices, id: \.self) { index in
                                let key = row[index]
                                keycap(key, width: pitch * key.units * scale - gap, height: height)
                                    .frame(width: pitch * key.units * scale)
                            }
                        }
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Self.bottom.indices, id: \.self) { index in
                            let key = Self.bottom[index]
                            keycap(key, width: pitch * key.units - gap, height: height)
                                .frame(width: pitch * key.units)
                        }
                        Spacer(minLength: 0)
                        keycap(Self.arrows[0], width: pitch - gap, height: height / 2)
                            .frame(width: pitch)
                        VStack(spacing: gap) {
                            keycap(Self.arrows[1], width: pitch - gap, height: (height - gap) / 2)
                            keycap(Self.arrows[2], width: pitch - gap, height: (height - gap) / 2)
                        }
                        .frame(width: pitch)
                        keycap(Self.arrows[3], width: pitch - gap, height: height / 2)
                            .frame(width: pitch)
                    }
                }
            }
            .aspectRatio(2.38, contentMode: .fit)
            if let extraKey {
                keycap(Key(Int(extraKey.key), extraKey.label), width: 64, height: 19)
            }
        }
        .accessibilityHidden(true)
    }

    private func keycap(_ key: Key, width: CGFloat, height: CGFloat) -> some View {
        let primary = key.code.map { UInt32($0) == shortcut?.key } ?? false
        let modifier = key.modifier.map { shortcut?.modifiers.contains($0) == true } ?? false
        let lit = primary || modifier
        let label = primary && key.code != kVK_Space && shortcut?.label.count == 1
            ? shortcut?.label ?? key.label : key.label
        return Text(label)
            .font(.system(size: max(6, min(10, height * 0.48)), weight: lit ? .bold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .foregroundStyle(lit ? (colorScheme == .dark ? Color.black : .white) : Color.secondary)
            .frame(width: max(2, width), height: max(2, height))
            .background(lit ? Color.accentColor : Color.primary.opacity(0.065), in: .rect(cornerRadius: 3))
            .overlay {
                RoundedRectangle(cornerRadius: 3).strokeBorder(lit ? .clear : .secondary.opacity(0.25), lineWidth: 0.75)
            }
    }
}

private struct TrackpadDiagram: View {
    let gesture: Gesture?

    var body: some View {
        Canvas { context, size in
            guard let gesture else { return }
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let unit = min(size.width, size.height)
            let color = Color.accentColor

            func fingers(at point: CGPoint, across direction: CGVector) {
                let spacing = unit * 0.11
                for index in 0..<gesture.fingers {
                    let offset = (CGFloat(index) - CGFloat(gesture.fingers - 1) / 2) * spacing
                    let center = CGPoint(x: point.x + direction.dx * offset, y: point.y + direction.dy * offset)
                    let ring = Path(ellipseIn: CGRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9))
                    context.fill(ring, with: .color(color.opacity(0.19)))
                    context.stroke(ring, with: .color(color), lineWidth: 1.6)
                }
            }

            switch gesture.motion {
            case .tap:
                fingers(at: mid, across: CGVector(dx: 1, dy: 0))
                let width = unit * (0.20 + 0.11 * CGFloat(gesture.fingers - 1))
                let outline = CGRect(x: mid.x - width / 2, y: mid.y - 14, width: width, height: 28)
                context.stroke(Path(roundedRect: outline, cornerRadius: 14), with: .color(color.opacity(0.50)),
                               style: StrokeStyle(lineWidth: 1.4, dash: [3, 4]))
            case .pinch, .spread:
                fingers(at: CGPoint(x: mid.x, y: mid.y - unit * 0.19), across: CGVector(dx: 1, dy: 0))
                for side in [-1.0, 1.0] {
                    let inside = CGPoint(x: mid.x + side * unit * 0.095, y: mid.y + unit * 0.14)
                    let outside = CGPoint(x: mid.x + side * unit * 0.35, y: inside.y)
                    let outward = gesture.motion == .spread
                    arrow(from: outward ? inside : outside, to: outward ? outside : inside, color: color, context: context)
                }
            default:
                let direction = gesture.motion.direction
                let start = CGPoint(x: mid.x - direction.dx * unit * 0.28, y: mid.y - direction.dy * unit * 0.28)
                let end = CGPoint(x: mid.x + direction.dx * unit * 0.30, y: mid.y + direction.dy * unit * 0.30)
                let tail = CGPoint(x: start.x + direction.dx * 12, y: start.y + direction.dy * 12)
                fingers(at: start, across: CGVector(dx: -direction.dy, dy: direction.dx))
                arrow(from: tail, to: end, color: color, context: context)
            }
        }
        .aspectRatio(1.78, contentMode: .fit)
        .frame(maxWidth: 240)
        .background(.background, in: .rect(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11).strokeBorder(.secondary.opacity(0.34), lineWidth: 1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func arrow(from start: CGPoint, to end: CGPoint, color: Color, context: GraphicsContext) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head: CGFloat = 10
        let path = Path { path in
            path.move(to: start)
            path.addLine(to: end)
            for angle in [angle - .pi / 5, angle + .pi / 5] {
                path.move(to: end)
                path.addLine(to: CGPoint(x: end.x - cos(angle) * head, y: end.y - sin(angle) * head))
            }
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }
}

private extension Motion {
    var direction: CGVector {
        let diagonal = CGFloat(1 / sqrt(2.0))
        switch self {
        case .left: return CGVector(dx: -1, dy: 0)
        case .right: return CGVector(dx: 1, dy: 0)
        case .up: return CGVector(dx: 0, dy: -1)
        case .down: return CGVector(dx: 0, dy: 1)
        case .upLeft: return CGVector(dx: -diagonal, dy: -diagonal)
        case .upRight: return CGVector(dx: diagonal, dy: -diagonal)
        case .downLeft: return CGVector(dx: -diagonal, dy: diagonal)
        case .downRight: return CGVector(dx: diagonal, dy: diagonal)
        case .pinch, .spread, .tap: return .zero
        }
    }
}
