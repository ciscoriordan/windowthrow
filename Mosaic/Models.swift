import AppKit
import Carbon.HIToolbox

struct Region: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    func frame(in screen: CGRect, margins: WindowMargins) -> CGRect {
        func edges(origin: Double, length: Double, start: Double, span: Double,
                   gap: Double, leading: Double, trailing: Double) -> (Double, Double) {
            let end = start + span
            let first = start <= 0 ? leading : gap / 2
            let last = end >= 1 - 1e-9 ? trailing : gap / 2
            let total = first + last
            let available = max(0, length * span - 1)
            let scale = total > available ? available / total : 1
            return ((origin + start * length + first * scale).rounded(),
                    (origin + end * length - last * scale).rounded())
        }

        let spacing = margins.enabled ? margins : WindowMargins()
        let (left, right) = edges(origin: screen.minX, length: screen.width, start: x, span: width,
                                  gap: spacing.horizontal, leading: spacing.left, trailing: spacing.right)
        let (top, bottom) = edges(origin: screen.minY, length: screen.height, start: y, span: height,
                                  gap: spacing.vertical, leading: spacing.top, trailing: spacing.bottom)
        return CGRect(x: left, y: top, width: max(1, right - left), height: max(1, bottom - top))
    }
}

struct WindowMargins: Codable, Equatable {
    var enabled = false
    var horizontal = 0.0
    var vertical = 0.0
    var left = 0.0
    var right = 0.0
    var top = 0.0
    var bottom = 0.0

    init() {}

    init(legacyGap gap: Double) {
        enabled = gap > 0
        horizontal = gap
        vertical = gap
        left = gap / 2
        right = gap / 2
        top = gap / 2
        bottom = gap / 2
    }
}

enum Placement: String, Codable, CaseIterable, Identifiable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case leftThird, middleThird, rightThird, leftTwoThirds, rightTwoThirds, fill

    var id: Self { self }

    var title: String {
        switch self {
        case .left: "Left half"
        case .right: "Right half"
        case .top: "Top half"
        case .bottom: "Bottom half"
        case .topLeft: "Top left quarter"
        case .topRight: "Top right quarter"
        case .bottomLeft: "Bottom left quarter"
        case .bottomRight: "Bottom right quarter"
        case .leftThird: "Left third"
        case .middleThird: "Middle third"
        case .rightThird: "Right third"
        case .leftTwoThirds: "Left two thirds"
        case .rightTwoThirds: "Right two thirds"
        case .fill: "Fill display"
        }
    }

    var region: Region {
        let third = 1.0 / 3
        switch self {
        case .left: return Region(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return Region(x: 0.5, y: 0, width: 0.5, height: 1)
        case .top: return Region(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom: return Region(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return Region(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return Region(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return Region(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return Region(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return Region(x: 0, y: 0, width: third, height: 1)
        case .middleThird: return Region(x: third, y: 0, width: third, height: 1)
        case .rightThird: return Region(x: 2 * third, y: 0, width: third, height: 1)
        case .leftTwoThirds: return Region(x: 0, y: 0, width: 2 * third, height: 1)
        case .rightTwoThirds: return Region(x: third, y: 0, width: 2 * third, height: 1)
        case .fill: return Region(x: 0, y: 0, width: 1, height: 1)
        }
    }
}

enum Command: Codable, Hashable {
    case grid, place(Placement), custom(Region), center, minimize, undo, nextDisplay, previousDisplay

    static let choices: [Self] = {
        let placement = [.grid] + Placement.allCases.map(Self.place)
        return placement + [.center, .minimize, .undo, .nextDisplay, .previousDisplay]
    }()

    var title: String {
        switch self {
        case .grid: "Open placement grid"
        case .place(let placement): placement.title
        case .custom: "Custom grid region"
        case .center: "Center window"
        case .minimize: "Minimize window"
        case .undo: "Undo last move"
        case .nextDisplay: "Move to next display"
        case .previousDisplay: "Move to previous display"
        }
    }
}

struct GridSize: Codable, Hashable {
    static let range = 2...12
    var columns = 6
    var rows = 4

    func region(from a: GridCell, to b: GridCell) -> Region {
        Region(x: Double(min(a.column, b.column)) / Double(columns),
               y: Double(min(a.row, b.row)) / Double(rows),
               width: Double(abs(a.column - b.column) + 1) / Double(columns),
               height: Double(abs(a.row - b.row) + 1) / Double(rows))
    }

    func cells(covering region: Region) -> (first: GridCell, last: GridCell) {
        func start(_ fraction: Double, count: Int) -> Int {
            min(count - 1, max(0, Int((fraction * Double(count) + 1e-9).rounded(.down))))
        }
        func end(_ fraction: Double, count: Int) -> Int {
            min(count - 1, max(0, Int((fraction * Double(count) - 1e-9).rounded(.up)) - 1))
        }
        return (GridCell(column: start(region.x, count: columns), row: start(region.y, count: rows)),
                GridCell(column: end(region.x + region.width, count: columns),
                         row: end(region.y + region.height, count: rows)))
    }
}

struct GridCell: Hashable {
    var column: Int
    var row: Int
}

struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    let rawValue: Int
    static let control = Self(rawValue: 1)
    static let option = Self(rawValue: 2)
    static let shift = Self(rawValue: 4)
    static let command = Self(rawValue: 8)
    static let choices: [Self] = [.control, .option, .shift, .command]

    init(rawValue: Int) { self.rawValue = rawValue }

    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }

    var names: String {
        Self.choices.filter { contains($0) }.map {
            switch $0 {
            case .control: "Control"
            case .option: "Option"
            case .shift: "Shift"
            default: "Command"
            }
        }.joined(separator: " + ")
    }

    var symbols: String {
        Self.choices.filter { contains($0) }.map {
            switch $0 {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            default: "⌘"
            }
        }.joined()
    }

    var carbon: UInt32 {
        var flags: UInt32 = 0
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.option) { flags |= UInt32(optionKey) }
        if contains(.shift) { flags |= UInt32(shiftKey) }
        if contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }
}

struct Shortcut: Codable, Hashable {
    var key: UInt32
    var modifiers: Modifiers
    var label: String
    var title: String {
        let symbol: String
        switch Int(key) {
        case kVK_Space: symbol = "␣"
        case kVK_Tab: symbol = "⇥"
        case kVK_Return: symbol = "↩"
        case kVK_ANSI_KeypadEnter: symbol = "⌤"
        case kVK_Delete: symbol = "⌫"
        case kVK_Escape: symbol = "⎋"
        default: return modifiers.symbols + label
        }
        return modifiers.symbols + symbol + " " + label
    }
    var spokenTitle: String {
        let arrows = ["←": "Left arrow", "→": "Right arrow", "↑": "Up arrow", "↓": "Down arrow"]
        let keyName = arrows[label] ?? label
        return modifiers.isEmpty ? keyName : "\(modifiers.names) + \(keyName)"
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key && lhs.modifiers == rhs.modifiers
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(modifiers)
    }
}

enum Motion: String, Codable, CaseIterable, Identifiable, Sendable {
    case left, right, up, down, upLeft, upRight, downLeft, downRight, pinch, spread, tap

    var id: Self { self }


    var title: String {
        switch self {
        case .left: "Swipe left"
        case .right: "Swipe right"
        case .up: "Swipe up"
        case .down: "Swipe down"
        case .upLeft: "Swipe up-left"
        case .upRight: "Swipe up-right"
        case .downLeft: "Swipe down-left"
        case .downRight: "Swipe down-right"
        case .pinch: "Pinch in"
        case .spread: "Spread out"
        case .tap: "Tap"
        }
    }
}

struct Gesture: Codable, Hashable {
    var fingers: Int
    var motion: Motion
    var modifiers: Modifiers


    var title: String {
        let chord = modifiers.isEmpty ? "" : modifiers.symbols + " "
        return "\(chord)\(fingers)-finger \(motion.title.lowercased())"
    }

    var spokenTitle: String {
        let motionName = "\(fingers)-finger \(motion.title.lowercased())"
        return modifiers.isEmpty ? motionName : "\(modifiers.names) + \(motionName)"
    }
}

enum Trigger: Codable, Hashable {
    case keyboard(Shortcut)
    case trackpad(Gesture)

    var title: String {
        switch self {
        case .keyboard(let shortcut): shortcut.title
        case .trackpad(let gesture): gesture.title
        }
    }

    var isGesture: Bool {
        if case .trackpad = self { return true }
        return false
    }

    var spokenTitle: String {
        switch self {
        case .keyboard(let shortcut): shortcut.spokenTitle
        case .trackpad(let gesture): gesture.spokenTitle
        }
    }
}

struct BindingRule: Codable, Hashable, Identifiable {
    var id = UUID()
    var trigger: Trigger
    var command: Command

    var isSupported: Bool {
        return true
    }

    static let defaults: [Self] = {
        let keys = shortcuts([
            (kVK_Space, "Space", .grid),
            (kVK_LeftArrow, "←", .place(.left)),
            (kVK_RightArrow, "→", .place(.right)),
            (kVK_UpArrow, "↑", .place(.fill)),
            (kVK_ANSI_Z, "Z", .undo)
        ])
        let motions = gestures([
            (.left, .place(.left)), (.right, .place(.right)),
            (.up, .place(.fill)), (.down, .undo)
        ])
        return keys + motions
    }()

    static let suggestions: [Self] = {
        let bindings = defaults + shortcuts([
            (kVK_DownArrow, "↓", .place(.bottom)),
            (kVK_ANSI_1, "1", .place(.topLeft)),
            (kVK_ANSI_2, "2", .place(.topRight)),
            (kVK_ANSI_3, "3", .place(.bottomLeft)),
            (kVK_ANSI_4, "4", .place(.bottomRight)),
            (kVK_ANSI_5, "5", .place(.leftThird)),
            (kVK_ANSI_6, "6", .place(.middleThird)),
            (kVK_ANSI_7, "7", .place(.rightThird)),
            (kVK_ANSI_C, "C", .center),
            (kVK_ANSI_M, "M", .minimize)
        ]) + shortcuts([
            (kVK_UpArrow, "↑", .place(.top)),
            (kVK_RightArrow, "→", .nextDisplay),
            (kVK_LeftArrow, "←", .previousDisplay)
        ], modifiers: [.control, .option, .shift])
        return bindings + gestures([
            (.upLeft, .place(.topLeft)), (.upRight, .place(.topRight)),
            (.downLeft, .place(.bottomLeft)), (.downRight, .place(.bottomRight)),
            (.pinch, .minimize), (.spread, .place(.fill)), (.tap, .grid)
        ]) + gestures([
            (.left, .previousDisplay), (.right, .nextDisplay)
        ], fingers: 4)
    }()

    static func available(_ suggestions: [Self], excluding rules: [Self]) -> [Self] {
        var occupied = Set(rules.map(\.trigger))
        return suggestions.filter { occupied.insert($0.trigger).inserted }
    }

    private static func shortcuts(_ keys: [(Int, String, Command)],
                                  modifiers: Modifiers = [.control, .option]) -> [Self] {
        keys.map { key, label, command in
            Self(trigger: .keyboard(Shortcut(key: UInt32(key), modifiers: modifiers, label: label)),
                 command: command)
        }
    }

    private static func gestures(_ motions: [(Motion, Command)], fingers: Int = 3,
                                 modifiers: Modifiers = .option) -> [Self] {
        motions.map { motion, command in
            Self(trigger: .trackpad(Gesture(fingers: fingers, motion: motion, modifiers: modifiers)), command: command)
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    struct Data: Codable {
        var bindings = BindingRule.defaults
        var grid = GridSize()
        var gesturesEnabled = true
        var snapOnDrag = false
        var dragSnapDistances = DragSnapDistances()
        // Retain the original gap for builds that read the v1 preference format.
        private var gap = 0.0
        var margins = WindowMargins()
        var showMenuBarIcon = true
        var keepGridOpen = false
        var cycleDisplays = false
        var animatePlacement = false
        var showPlacementPreview = true
        var resetGridOnOpen = false
        var lastGrid: GridSize?

        var openingGrid: GridSize { resetGridOnOpen ? grid : lastGrid ?? grid }

        init() {}

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            bindings = try values.decode([BindingRule].self, forKey: .bindings)
            grid = try values.decode(GridSize.self, forKey: .grid)
            gesturesEnabled = try values.decode(Bool.self, forKey: .gesturesEnabled)
            snapOnDrag = try values.decodeIfPresent(Bool.self, forKey: .snapOnDrag) ?? false
            dragSnapDistances = try values.decodeIfPresent(DragSnapDistances.self, forKey: .dragSnapDistances) ?? .init()
            gap = try values.decodeIfPresent(Double.self, forKey: .gap) ?? 0
            margins = try values.decodeIfPresent(WindowMargins.self, forKey: .margins) ?? WindowMargins(legacyGap: gap)
            showMenuBarIcon = try values.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? true
            keepGridOpen = try values.decodeIfPresent(Bool.self, forKey: .keepGridOpen) ?? false
            cycleDisplays = try values.decodeIfPresent(Bool.self, forKey: .cycleDisplays) ?? false
            animatePlacement = try values.decodeIfPresent(Bool.self, forKey: .animatePlacement) ?? false
            showPlacementPreview = try values.decodeIfPresent(Bool.self, forKey: .showPlacementPreview) ?? true
            resetGridOnOpen = try values.decodeIfPresent(Bool.self, forKey: .resetGridOnOpen) ?? false
            lastGrid = try values.decodeIfPresent(GridSize.self, forKey: .lastGrid)
        }
    }

    private let defaults: UserDefaults
    private let storageKey = "mosaic.preferences.v1"
    @Published var data: Data {
        didSet {
            if let encoded = try? JSONEncoder().encode(data) { defaults.set(encoded, forKey: storageKey) }
        }
    }

    convenience init() {
        let legacyDomains = [
            "com.motomatic.windowthrow": "com.motomatic.mosaic",
            "com.motomatic.windowthrow.debug": "com.motomatic.mosaic.debug",
        ]
        self.init(defaults: .standard, legacyDomain: legacyDomains[Bundle.main.bundleIdentifier ?? ""])
    }

    init(defaults: UserDefaults, legacyDomain: String? = nil) {
        self.defaults = defaults
        if let encoded = defaults.data(forKey: storageKey) {
            data = (try? JSONDecoder().decode(Data.self, from: encoded)) ?? Data()
        } else if let legacyDomain,
                  let encoded = defaults.persistentDomain(forName: legacyDomain)?[storageKey] as? Foundation.Data,
                  let decoded = try? JSONDecoder().decode(Data.self, from: encoded) {
            data = decoded
            defaults.set(encoded, forKey: storageKey)
        } else {
            data = Data()
        }
    }
}
