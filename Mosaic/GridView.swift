import AppKit
import Carbon.HIToolbox
import SwiftUI

struct SelectionGrid: View {
    let size: GridSize
    @Binding var first: GridCell
    @Binding var last: GridCell
    var commit: (() -> Void)?
    @State private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width / Double(size.columns)
            let height = geometry.size.height / Double(size.rows)
            let selection = size.region(from: first, to: last)
            ZStack(alignment: .topLeading) {
                Path { path in
                    for column in 1..<size.columns {
                        let x = Double(column) * width
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                    for row in 1..<size.rows {
                        let y = Double(row) * height
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }
                .stroke(.quaternary, lineWidth: 1)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.accentColor.opacity(0.22))
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .frame(width: max(1, selection.width * geometry.size.width - 6),
                           height: max(1, selection.height * geometry.size.height - 6))
                    .offset(x: selection.x * geometry.size.width + 3, y: selection.y * geometry.size.height + 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.quinary)
            .clipShape(.rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                func cell(at point: CGPoint) -> GridCell {
                    GridCell(column: min(size.columns - 1, max(0, Int(point.x / width))),
                             row: min(size.rows - 1, max(0, Int(point.y / height))))
                }
                if !dragging {
                    first = cell(at: value.startLocation)
                    dragging = true
                }
                last = cell(at: value.location)
            }.onEnded { _ in
                dragging = false
                commit?()
            })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Placement Grid")
        .accessibilityValue("Columns \(min(first.column, last.column) + 1) to \(max(first.column, last.column) + 1), rows \(min(first.row, last.row) + 1) to \(max(first.row, last.row) + 1)")
    }
}

@MainActor
final class GridPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    var onKey: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown || event.type == .flagsChanged {
            if onKey?(event) == true { return }
        }
        super.sendEvent(event)
    }
}

struct PlacementView: View {
    @ObservedObject var selection: GridSelection
    let onPlace: () -> Void
    let onPreview: () -> Void
    let onResize: (GridSize) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.split.2x2")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 23))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(selection.windowName).font(.headline).lineLimit(1)
                    Text(selection.displayName).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            SelectionGrid(size: selection.size, first: $selection.first, last: $selection.last, commit: onPlace)
            HStack(spacing: 16) {
                Stepper("\(selection.baseSize.columns) columns", value: dimension(\.columns), in: GridSize.range)
                Stepper("\(selection.baseSize.rows) rows", value: dimension(\.rows), in: GridSize.range)
            }
            .controlSize(.small)
            HStack {
                Text("← ↑ ↓ → to move, ⇧ Shift to extend")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Spacer()
                Toggle("Fine Grid", isOn: Binding(get: { selection.fine }, set: { _ in selection.togglePrecision() }))
                    .toggleStyle(.button)
                    .help("Tap ⌥ Option to switch grid precision")
                Button("Place Window", action: onPlace)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(17)
        .frame(width: 386, height: 322)
        .onChange(of: selection.region) { _, _ in onPreview() }
    }

    private func dimension(_ key: WritableKeyPath<GridSize, Int>) -> Binding<Int> {
        Binding(get: { selection.baseSize[keyPath: key] }, set: { count in
            var size = selection.baseSize
            size[keyPath: key] = count
            onResize(size)
        })
    }
}

@MainActor
final class GridSelection: ObservableObject {
    @Published var first = GridCell(column: 0, row: 0)
    @Published var last: GridCell
    @Published private(set) var baseSize: GridSize
    @Published private(set) var fine = false
    @Published var windowName: String
    @Published var displayName: String

    var size: GridSize { fine ? GridSize(columns: baseSize.columns * 2, rows: baseSize.rows * 2) : baseSize }
    var region: Region { size.region(from: first, to: last) }

    init(size: GridSize, windowName: String, displayName: String) {
        baseSize = size
        self.windowName = windowName
        self.displayName = displayName
        last = GridCell(column: size.columns / 2 - 1, row: size.rows - 1)
    }

    func resize(to newSize: GridSize) {
        let previous = region
        baseSize = newSize
        (first, last) = size.cells(covering: previous)
    }

    func togglePrecision() {
        let previous = region
        fine.toggle()
        (first, last) = size.cells(covering: previous)
    }

    func handle(_ event: NSEvent) -> Bool {
        let size = size
        let dx: Int
        let dy: Int
        switch Int(event.keyCode) {
        case kVK_LeftArrow: (dx, dy) = (-1, 0)
        case kVK_RightArrow: (dx, dy) = (1, 0)
        case kVK_UpArrow: (dx, dy) = (0, -1)
        case kVK_DownArrow: (dx, dy) = (0, 1)
        default: return false
        }
        if event.modifierFlags.contains(.shift) {
            last = GridCell(column: min(size.columns - 1, max(0, last.column + dx)),
                            row: min(size.rows - 1, max(0, last.row + dy)))
        } else {
            let x = min(max(dx, -min(first.column, last.column)), size.columns - 1 - max(first.column, last.column))
            let y = min(max(dy, -min(first.row, last.row)), size.rows - 1 - max(first.row, last.row))
            first = GridCell(column: first.column + x, row: first.row + y)
            last = GridCell(column: last.column + x, row: last.row + y)
        }
        return true
    }
}
