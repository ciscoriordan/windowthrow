import AppKit
import SwiftUI

struct DragSnapPreview: View {
    private struct Display: Identifiable {
        let id: CGDirectDisplayID
        let name: String
        let frame: CGRect

        init?(screen: NSScreen) {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  !screen.frame.isEmpty else { return nil }
            id = number.uint32Value
            name = screen.localizedName
            frame = screen.frame
        }
    }

    private struct Handle: Equatable {
        static let all = [
            Handle(x: 0.5, y: 0), Handle(x: 1, y: 0.5),
            Handle(x: 0.5, y: 1), Handle(x: 0, y: 0.5),
            Handle(x: 0, y: 0), Handle(x: 1, y: 0),
            Handle(x: 0, y: 1), Handle(x: 1, y: 1),
        ]

        let x: CGFloat
        let y: CGFloat
        var zone: DragSnapDistances.Zone { x == 0.5 || y == 0.5 ? .edge : .corner }

        func position(in screen: CGRect, depth: CGFloat) -> CGPoint {
            CGPoint(x: screen.minX + x * screen.width + (1 - 2 * x) * depth,
                    y: screen.minY + y * screen.height + (1 - 2 * y) * depth)
        }

        func inwardTravel(_ translation: CGSize) -> CGFloat {
            let projected = (1 - 2 * x) * translation.width + (1 - 2 * y) * translation.height
            return zone == .corner ? projected / 2 : projected
        }
    }

    private struct Resize {
        let handle: Handle
        let initialDistance: CGFloat
    }

    @Binding var distances: DragSnapDistances
    @State private var displays: [Display] = []
    @State private var selectedID: CGDirectDisplayID?
    @State private var resize: Resize?
    @GestureState private var resizing = false

    private let edgeColor = Color(nsColor: .systemBlue)
    private let cornerColor = Color(nsColor: .systemOrange)

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Hit box preview").font(.subheadline.weight(.semibold))
                if displays.count > 1 {
                    Spacer(minLength: 0)
                    Picker("Preview display", selection: $selectedID) {
                        ForEach(displays) { display in
                            Text(display.name).tag(Optional(display.id))
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 160)
                }
            }
            if let display = displays.first(where: { $0.id == selectedID }) ?? displays.first {
                let sizes = distances.resolved(on: display.frame)
                diagram(for: display.frame, edge: sizes.edge, corner: sizes.corner)
                    .frame(height: 120)
                    .accessibilityHidden(true)
                HStack(spacing: 14) {
                    legend("Edges", points: sizes.edge, color: edgeColor)
                    legend("Corners", points: sizes.corner, color: cornerColor)
                }
                Text("Drag a handle to resize.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No display available").foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: refreshDisplays)
        .onChange(of: selectedID) { _, _ in resize = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refreshDisplays()
        }
    }

    private func refreshDisplays() {
        displays = NSScreen.screens.compactMap(Display.init(screen:))
        if !displays.contains(where: { $0.id == selectedID }) {
            selectedID = displays.first?.id
        }
    }

    private func diagram(for display: CGRect, edge: CGFloat, corner: CGFloat) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            if size.width > 10, size.height > 10 {
                let scale = min((size.width - 10) / display.width, (size.height - 10) / display.height)
                let width = display.width * scale
                let height = display.height * scale
                let screen = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
                let depth = edge * scale
                let side = corner * scale

                Canvas { context, _ in
                    drawZones(in: screen, edge: depth, corner: side, context: context)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2)
                    .updating($resizing) { _, active, _ in active = true }
                    .onChanged { drag in
                        if resize == nil {
                            guard let handle = handle(at: drag.startLocation, in: screen, edge: depth, corner: side) else { return }
                            resize = Resize(handle: handle, initialDistance: handle.zone == .edge ? edge : corner)
                        }
                        guard let resize else { return }
                        let travel = resize.handle.inwardTravel(drag.translation)
                        guard travel != 0 else { return }
                        let distance = resize.initialDistance + travel / scale
                        var updated = distances
                        updated.resize(resize.handle.zone, to: distance, on: display)
                        if updated != distances { distances = updated }
                    })
                .onChange(of: resizing) { _, active in
                    if !active { resize = nil }
                }
            }
        }
    }

    private func handle(at point: CGPoint, in screen: CGRect, edge: CGFloat, corner: CGFloat) -> Handle? {
        func separation(_ handle: Handle) -> CGFloat {
            let center = handle.position(in: screen, depth: handle.zone == .edge ? edge : corner)
            return hypot(point.x - center.x, point.y - center.y)
        }
        let nearest = Handle.all.min { separation($0) < separation($1) }
        if let nearest, separation(nearest) <= 9 { return nearest }
        guard screen.contains(point) else { return nil }
        let horizontal = min(point.x - screen.minX, screen.maxX - point.x)
        let vertical = min(point.y - screen.minY, screen.maxY - point.y)
        let zone: DragSnapDistances.Zone
        if horizontal <= corner, vertical <= corner {
            zone = .corner
        } else if min(horizontal, vertical) <= edge {
            zone = .edge
        } else {
            return nil
        }
        return Handle.all.filter { $0.zone == zone }.min { separation($0) < separation($1) }
    }

    private func drawZones(in screen: CGRect, edge: CGFloat, corner: CGFloat, context: GraphicsContext) {
        let outline = Path(screen)
        var edges = outline
        edges.addRect(screen.insetBy(dx: edge, dy: edge))
        var corners = Path()
        for x in [screen.minX, screen.maxX - corner] {
            for y in [screen.minY, screen.maxY - corner] {
                corners.addRect(CGRect(x: x, y: y, width: corner, height: corner))
            }
        }
        context.fill(outline, with: .color(Color(nsColor: .controlBackgroundColor)))
        var edgeContext = context
        edgeContext.clip(to: corners, options: .inverse)
        edgeContext.fill(edges, with: .color(edgeColor.opacity(0.42)), style: FillStyle(eoFill: true))
        context.fill(corners, with: .color(cornerColor.opacity(0.65)))
        context.stroke(outline, with: .color(.secondary.opacity(0.55)), lineWidth: 1)

        for handle in Handle.all {
            let isEdge = handle.zone == .edge
            let center = handle.position(in: screen, depth: isEdge ? edge : corner)
            let radius: CGFloat = resize?.handle == handle ? 4.5 : 3.5
            let grip = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                              width: 2 * radius, height: 2 * radius))
            context.fill(grip, with: .color(isEdge ? edgeColor : cornerColor))
            context.stroke(grip, with: .color(Color(nsColor: .controlBackgroundColor)), lineWidth: 1.25)
        }
    }

    private func legend(_ title: String, points: CGFloat, color: Color) -> some View {
        let distance = Double(points).formatted(FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)))
        return HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
            Text("\(title) \(distance) pt").monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
