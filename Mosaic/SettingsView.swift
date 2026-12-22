import AppKit
import SwiftUI

struct SettingsView: View {
    enum Section: String, CaseIterable, Identifiable {
        case general = "General", keyboard = "Keyboard", trackpad = "Trackpad", layout = "Layout"
        var id: Self { self }
        var toolbarIdentifier: NSToolbarItem.Identifier { .init("WindowThrow.Settings.\(rawValue)") }
        var icon: String {
            switch self {
            case .general: "gearshape"
            case .keyboard: "keyboard"
            case .trackpad: "hand.tap"
            case .layout: "rectangle.split.2x2"
            }
        }
    }

    @ObservedObject var preferences: Preferences
    @ObservedObject var app: MosaicController
    private var section: Section { app.settingsSection }
    private var bindings: [BindingRule] { preferences.data.bindings.filter(\.isSupported) }
    @State private var selected: BindingRule.ID?
    @State private var editing: BindingDraft?
    @State private var showingSuggestions = false
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 0) {
            if !app.trusted {
                HStack(spacing: 12) {
                    Label("Allow Accessibility access to move and resize windows.", systemImage: "hand.raised")
                    Spacer()
                    Button("Open System Settings", action: app.requestWindowPlacement)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(.quinary)
                Divider()
            }
            Group {
                switch section {
                case .general: general
                case .keyboard: bindings(gestures: false)
                case .trackpad: bindings(gestures: true)
                case .layout: layout
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(minWidth: 750, minHeight: 450)
        .onChange(of: section, initial: true) { _, section in
            selected = bindings.first { $0.trigger.isGesture == (section == .trackpad) }?.id
        }
        .sheet(item: $editing) { draft in
            BindingEditor(draft: draft, grid: preferences.data.grid, existing: preferences.data.bindings,
                          setRecording: app.setRecording) { rule in
                if let index = preferences.data.bindings.firstIndex(where: { $0.id == rule.id }) {
                    preferences.data.bindings[index] = rule
                } else {
                    preferences.data.bindings.append(rule)
                }
                app.applyPreferences()
                selected = rule.id
                editing = nil
            }
        }
        .sheet(isPresented: $showingSuggestions) {
            InputSuggestionsView(gestures: section == .trackpad, preferences: preferences, add: addSuggestions)
        }
        .confirmationDialog("Restore default bindings?", isPresented: $confirmReset) {
            Button("Restore Default Bindings", role: .destructive) {
                preferences.data.bindings = BindingRule.defaults
                selected = preferences.data.bindings.first { $0.trigger.isGesture == (section == .trackpad) }?.id
                app.applyPreferences()
            }
        } message: {
            Text("Your keyboard and trackpad bindings will be replaced.")
        }
    }

    private func bindings(gestures: Bool) -> some View {
        let rules = bindings.filter { $0.trigger.isGesture == gestures }
        let active = rules.first { $0.id == selected } ?? rules.first
        return VStack(alignment: .leading, spacing: 12) {
            if gestures {
                Toggle("Enable trackpad gestures", isOn: $preferences.data.gesturesEnabled)
                    .onChange(of: preferences.data.gesturesEnabled) { _, _ in app.applyPreferences() }
                if preferences.data.gesturesEnabled, app.deviceCount == 0, !rules.isEmpty {
                    Text("Connect a trackpad to use these bindings.").foregroundStyle(.secondary)
                }
                if app.deviceCount == -1 {
                    Text("Trackpad input is unavailable on this version of macOS.").foregroundStyle(.secondary)
                }
            } else {
                Text("Shortcuts work from any app.").foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 16) {
                if rules.isEmpty {
                    ContentUnavailableView(gestures ? "No Gestures" : "No Shortcuts",
                                           systemImage: gestures ? Section.trackpad.icon : Section.keyboard.icon)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(rules, selection: $selected) { rule in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.command.title)
                                if app.failedKeys.contains(rule.id) {
                                    Text("Shortcut is unavailable").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Text(rule.trigger.title)
                                .font(.system(.body, design: gestures ? .default : .monospaced))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(rule.trigger.spokenTitle)
                                .lineLimit(1)
                            Button {
                                selected = rule.id
                                editing = BindingDraft(rule: rule)
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                            .help("Edit \(rule.trigger.title)")
                            .accessibilityLabel("Edit \(rule.trigger.title)")
                            Button {
                                preferences.data.bindings.removeAll { $0.id == rule.id }
                                if selected == rule.id {
                                    selected = preferences.data.bindings.first { $0.trigger.isGesture == gestures }?.id
                                }
                                app.applyPreferences()
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove \(rule.trigger.title)")
                            .accessibilityLabel("Remove \(rule.trigger.title)")
                        }
                        .padding(.vertical, 5)
                    }
                    .listStyle(.inset)
                    .border(.quaternary)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(active?.command.title ?? "Input Preview")
                        .font(.headline)
                    InputPreview(trigger: active?.trigger, gestures: gestures)
                }
                .frame(width: 325)
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button {
                    editing = BindingDraft(gestures: gestures)
                } label: {
                    Label(gestures ? "Add Gesture" : "Add Shortcut", systemImage: "plus")
                }
                Button(gestures ? "Suggested Gestures…" : "Suggested Shortcuts…") {
                    showingSuggestions = true
                }
                Spacer()
                Button("Restore Defaults…") { confirmReset = true }
            }
        }
        .padding(22)
    }

    private func addSuggestions(_ proposals: [BindingRule]) {
        let additions = BindingRule.available(proposals, excluding: preferences.data.bindings).map {
            BindingRule(trigger: $0.trigger, command: $0.command)
        }
        guard let first = additions.first else { return }
        preferences.data.bindings.append(contentsOf: additions)
        selected = first.id
        app.applyPreferences()
    }

    private var layout: some View {
        Form {
            SwiftUI.Section("Drag to Snap") {
                Toggle("Snap windows when dragged to display edges", isOn: $preferences.data.snapOnDrag)
                    .onChange(of: preferences.data.snapOnDrag) { _, _ in app.updateDragSnapping() }
                if preferences.data.snapOnDrag {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Use automatic snap distances", isOn: $preferences.data.dragSnapDistances.automatic)
                            if !preferences.data.dragSnapDistances.automatic {
                                snapDistance("Edge distance", value: $preferences.data.dragSnapDistances.edge)
                                snapDistance("Corner distance", value: $preferences.data.dragSnapDistances.corner)
                                Text("Corner distance applies to both edges. Long distances are limited on smaller displays.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        DragSnapPreview(distances: $preferences.data.dragSnapDistances)
                            .frame(maxWidth: .infinity)
                    }
                    Text("Drag a window by its title bar. Turn off the drag-to-tile options in macOS Desktop & Dock settings to use WindowThrow’s placement.")
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: preferences.data.dragSnapDistances) { _, _ in app.updateDragSnapping() }
            SwiftUI.Section("Placement") {
                Toggle("Show placement preview", isOn: $preferences.data.showPlacementPreview)
                Toggle("Animate window placement", isOn: $preferences.data.animatePlacement)
            }
            gridSettings
            SwiftUI.Section("Margins") {
                Toggle("Use margins", isOn: $preferences.data.margins.enabled)
                Group {
                    margin("Horizontal window gap", value: $preferences.data.margins.horizontal)
                    margin("Vertical window gap", value: $preferences.data.margins.vertical)
                    margin("Left screen edge", value: $preferences.data.margins.left)
                    margin("Right screen edge", value: $preferences.data.margins.right)
                    margin("Top screen edge", value: $preferences.data.margins.top)
                    margin("Bottom screen edge", value: $preferences.data.margins.bottom)
                }
                .disabled(!preferences.data.margins.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private func snapDistance(_ title: String, value: Binding<Int>) -> some View {
        let distance = Binding(
            get: { DragSnapDistances.clamped(value.wrappedValue) },
            set: { value.wrappedValue = DragSnapDistances.clamped($0) }
        )
        return LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: distance, format: .number.grouping(.never))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48)
                Text("pt").foregroundStyle(.secondary)
                Stepper(title, value: distance, in: DragSnapDistances.customRange)
                    .labelsHidden()
            }
        }
    }

    private var general: some View {
        Form {
            SwiftUI.Section("WindowThrow") {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Image("Wordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 21)
                        .accessibilityLabel("WindowThrow")
                }
                Toggle("Start at login", isOn: Binding(
                    get: { app.loginStatus == .enabled || app.loginStatus == .requiresApproval },
                    set: app.setLaunchAtLogin))
                if app.loginStatus == .requiresApproval {
                    LabeledContent("Allow WindowThrow under Login Items") {
                        Button("Open System Settings", action: app.openLoginItems)
                    }
                }
                if let error = app.loginError {
                    Text(error).foregroundStyle(.secondary)
                }
                Toggle("Show in menu bar", isOn: $preferences.data.showMenuBarIcon)
                if !preferences.data.showMenuBarIcon {
                    Text("Open WindowThrow from Finder to return to Settings.")
                        .foregroundStyle(.secondary)
                }
            }
            SwiftUI.Section("Window placement") {
                Toggle("Keep Placement Grid open until dismissed", isOn: $preferences.data.keepGridOpen)
                Toggle("Cycle displays when repeating a placement shortcut", isOn: $preferences.data.cycleDisplays)
            }
        }
        .formStyle(.grouped)
        .onChange(of: preferences.data.showMenuBarIcon) { _, _ in app.updateMenuBarVisibility() }
    }

    private var gridSettings: some View {
        SwiftUI.Section("Placement Grid") {
            Stepper(value: $preferences.data.grid.columns, in: GridSize.range) {
                LabeledContent("Columns", value: String(preferences.data.grid.columns))
            }
            Stepper(value: $preferences.data.grid.rows, in: GridSize.range) {
                LabeledContent("Rows", value: String(preferences.data.grid.rows))
            }
            Toggle("Reset to this size when the grid opens", isOn: $preferences.data.resetGridOnOpen)
        }
        .onChange(of: preferences.data.grid) { _, _ in preferences.data.lastGrid = nil }
    }

    private func margin(_ title: String, value: Binding<Double>) -> some View {
        Stepper(value: value, in: 0...300, step: 1) {
            LabeledContent(title, value: "\(value.wrappedValue.formatted()) pt")
        }
    }
}

struct InputSuggestionsView: View {
    @Environment(\.dismiss) private var dismiss
    let gestures: Bool
    @ObservedObject var preferences: Preferences
    let add: ([BindingRule]) -> Void
    @State private var selected: BindingRule.ID?

    private var suggestions: [BindingRule] {
        BindingRule.suggestions.filter { $0.trigger.isGesture == gestures }
    }

    private var available: [BindingRule] {
        BindingRule.available(suggestions, excluding: preferences.data.bindings)
    }

    private func existing(for rule: BindingRule) -> BindingRule? {
        preferences.data.bindings.first { $0.trigger == rule.trigger }
    }

    var body: some View {
        let active = suggestions.first { $0.id == selected } ?? available.first ?? suggestions.first
        let availableIDs = Set(available.map(\.id))
        let ordered = available + suggestions.filter { !availableIDs.contains($0.id) }
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(gestures ? "Suggested Gestures" : "Suggested Shortcuts")
                    .font(.title2.bold())
                Spacer()
                CloseButton { dismiss() }
            }
            HStack(alignment: .top, spacing: 16) {
                List(ordered, selection: $selected) { rule in
                    HStack(spacing: 9) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rule.command.title)
                            Text(rule.trigger.title)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(rule.trigger.spokenTitle)
                        }
                        Spacer()
                        if let match = existing(for: rule) {
                            Text(match.command == rule.command ? "Added" : "In use")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .help(match.command.title)
                        } else {
                            Button {
                                selected = rule.id
                                add([rule])
                            } label: {
                                Image(systemName: "plus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Add \(rule.command.title)")
                            .accessibilityLabel("Add \(rule.command.title)")
                        }
                    }
                    .padding(.vertical, 5)
                }
                .listStyle(.inset)
                .border(.quaternary)
                VStack(alignment: .leading, spacing: 9) {
                    if let active { Text(active.command.title).font(.headline) }
                    InputPreview(trigger: active?.trigger, gestures: gestures)
                    if let active, let match = existing(for: active) {
                        Text(match.command == active.command ? "Added" : "Currently assigned to \(match.command.title).")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 320)
            }
            HStack {
                Button("Add All Available") {
                    add(available)
                    dismiss()
                }
                .disabled(available.isEmpty)
                Spacer()
                Button(gestures ? "Add Gesture" : "Add Shortcut") {
                    if let active { add([active]) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(active.flatMap { existing(for: $0) } != nil || active == nil)
            }
        }
        .padding(22)
        .frame(width: 745, height: 430)
        .onAppear { selected = available.first?.id ?? suggestions.first?.id }
    }
}

struct BindingDraft: Identifiable {
    var id = UUID()
    var gestures: Bool
    var shortcut: Shortcut?
    var gesture = Gesture(fingers: 3, motion: .left, modifiers: .option)
    var command: Command = .place(.left)

    init(gestures: Bool) { self.gestures = gestures }

    init(rule: BindingRule) {
        id = rule.id
        command = rule.command
        gestures = rule.trigger.isGesture
        switch rule.trigger {
        case .keyboard(let shortcut): self.shortcut = shortcut
        case .trackpad(let gesture): self.gesture = gesture
        }
    }

    var trigger: Trigger? { gestures ? .trackpad(gesture) : shortcut.map(Trigger.keyboard) }
}

struct BindingEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: BindingDraft
    let grid: GridSize
    let existing: [BindingRule]
    let setRecording: (Bool) -> Void
    let save: (BindingRule) -> Void
    @State private var pickingRegion = false
    @State private var first = GridCell(column: 0, row: 0)
    @State private var last = GridCell(column: 1, row: 1)
    @State private var customSelectionChanged = false
    @State private var recorder: Any?
    @State private var recordError: String?

    private var isDuplicate: Bool {
        existing.contains { $0.id != draft.id && $0.trigger == draft.trigger }
    }

    private var needsModifier: Bool {
        draft.gestures && draft.gesture.fingers == 2 && draft.gesture.modifiers.isEmpty
    }

    private var region: Region {
        if !customSelectionChanged, case .custom(let original) = draft.command { return original }
        return grid.region(from: first, to: last)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(draft.gestures ? "Trackpad Gesture" : "Keyboard Shortcut").font(.title2.bold())
                Spacer()
                CloseButton { dismiss() }
            }
            if draft.gestures {
                Picker("Fingers", selection: $draft.gesture.fingers) {
                    ForEach(2...5, id: \.self) { Text(String($0)).tag($0) }
                }
                Picker("Motion", selection: $draft.gesture.motion) {
                    ForEach(Motion.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Hold while gesturing") {
                    ForEach(Modifiers.choices, id: \.self) { key in
                        Toggle("\(key.symbols) \(key.names)", isOn: Binding(
                            get: { draft.gesture.modifiers.contains(key) },
                            set: { enabled in
                                if enabled { draft.gesture.modifiers.insert(key) }
                                else { draft.gesture.modifiers.remove(key) }
                            }))
                    }
                }
            } else {
                LabeledContent("Shortcut") {
                    Button(recorder != nil ? "Press a key combination…" : draft.shortcut?.title ?? "Record Shortcut") {
                        startRecording()
                    }
                }
            }
            InputPreview(trigger: draft.trigger, gestures: draft.gestures)

            Picker("Action", selection: Binding(get: { pickingRegion ? .custom(region) : draft.command },
                                                set: { command in
                if case .custom = command { pickingRegion = true } else {
                    pickingRegion = false
                    draft.command = command
                }
            })) {
                ForEach(Command.choices, id: \.self) { Text($0.title).tag($0) }
                Text("Custom grid region").tag(Command.custom(region))
            }
            if pickingRegion {
                SelectionGrid(size: grid, first: $first, last: $last) { customSelectionChanged = true }
                    .frame(height: 160)
                Text("Drag across the cells this window should occupy.").foregroundStyle(.secondary)
            }
            if let recordError {
                Text(recordError).foregroundStyle(.orange)
            } else if isDuplicate {
                Text("This input already has an action. Edit its existing binding to change it.").foregroundStyle(.orange)
            } else if needsModifier {
                Text("Choose a modifier for two-finger gestures.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Save") {
                    guard let trigger = draft.trigger else { return }
                    save(BindingRule(id: draft.id, trigger: trigger, command: pickingRegion ? .custom(region) : draft.command))
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft.trigger == nil || isDuplicate || needsModifier || recorder != nil)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear {
            if case .custom(let original) = draft.command {
                pickingRegion = true
                first = GridCell(column: min(grid.columns - 1, Int((original.x * Double(grid.columns)).rounded())),
                                 row: min(grid.rows - 1, Int((original.y * Double(grid.rows)).rounded())))
                last = GridCell(column: max(first.column, Int(((original.x + original.width) * Double(grid.columns)).rounded()) - 1),
                                row: max(first.row, Int(((original.y + original.height) * Double(grid.rows)).rounded()) - 1))
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        guard recorder == nil else { return }
        recordError = nil
        setRecording(true)
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = Modifiers(event.modifierFlags)
            if event.keyCode == 53 && modifiers.isEmpty {
                stopRecording()
                return nil
            }
            guard !modifiers.intersection([.control, .option, .command]).isEmpty else {
                recordError = "Include ⌃ Control, ⌥ Option, or ⌘ Command."
                return nil
            }
            let names: [UInt16: String] = [
                36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 76: "Enter",
                115: "Home", 116: "Page Up", 117: "Forward Delete", 119: "End", 121: "Page Down",
                123: "←", 124: "→", 125: "↓", 126: "↑",
                122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
                100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
            ]
            let label = names[event.keyCode] ?? event.characters(byApplyingModifiers: [])?.uppercased()
            draft.shortcut = Shortcut(key: UInt32(event.keyCode), modifiers: modifiers,
                                      label: label.flatMap { $0.isEmpty ? nil : $0 } ?? "Key \(event.keyCode)")
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        guard let recorder else { return }
        NSEvent.removeMonitor(recorder)
        self.recorder = nil
        recordError = nil
        setRecording(false)
    }
}

struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .close, action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
        }
        .buttonBorderShape(.circle)
        .keyboardShortcut(.cancelAction)
        .help("Close")
        .accessibilityLabel("Close")
    }
}
