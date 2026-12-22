import XCTest
@testable import WindowThrow

final class MosaicTests: XCTestCase {

    func testGridUsesInclusiveCellsFromEitherDirection() {
        let grid = GridSize(columns: 6, rows: 4)
        let a = GridCell(column: 4, row: 2)
        let b = GridCell(column: 2, row: 0)
        let region = Region(x: 1.0 / 3, y: 0, width: 0.5, height: 0.75)
        XCTAssertEqual(grid.region(from: a, to: b), region)
        XCTAssertEqual(grid.region(from: b, to: a), region)
    }

    func testAdjacentRegionsLeaveExactlyOneGapOnNegativeOriginDisplay() {
        let display = CGRect(x: -1001, y: -250, width: 1001, height: 720)
        let margins = WindowMargins(legacyGap: 12)
        let left = Placement.left.region.frame(in: display, margins: margins)
        let right = Placement.right.region.frame(in: display, margins: margins)
        XCTAssertEqual(right.minX - left.maxX, 12)
        XCTAssertEqual(left.minX - display.minX, 6)
        XCTAssertEqual(display.maxX - right.maxX, 6)
    }

    func testSeparateWindowGapsAndScreenMargins() {
        let display = CGRect(x: -1000, y: 40, width: 1000, height: 800)
        var margins = WindowMargins()
        margins.enabled = true
        margins.horizontal = 18
        margins.vertical = 26
        margins.left = 10
        margins.right = 12
        margins.top = 15
        margins.bottom = 20
        let topLeft = Placement.topLeft.region.frame(in: display, margins: margins)
        let bottomRight = Placement.bottomRight.region.frame(in: display, margins: margins)
        XCTAssertEqual(topLeft, CGRect(x: -990, y: 55, width: 481, height: 372))
        XCTAssertEqual(bottomRight, CGRect(x: -491, y: 453, width: 479, height: 367))
        margins.enabled = false
        XCTAssertEqual(Placement.fill.region.frame(in: display, margins: margins), display)
    }

    func testDragSnapDestinationsOnOffsetDisplay() {
        let display = CGRect(x: -1200, y: -200, width: 1200, height: 800)
        let destinations: [(CGPoint, Placement)] = [
            (CGPoint(x: -1120, y: -120), .topLeft),
            (CGPoint(x: -80, y: -120), .topRight),
            (CGPoint(x: -1120, y: 520), .bottomLeft),
            (CGPoint(x: -80, y: 520), .bottomRight),
            (CGPoint(x: -1166, y: 200), .left),
            (CGPoint(x: -34, y: 200), .right),
            (CGPoint(x: -600, y: -166), .fill),
            (CGPoint(x: -1080, y: 566), .leftThird),
            (CGPoint(x: -840, y: 566), .leftTwoThirds),
            (CGPoint(x: -600, y: 566), .middleThird),
            (CGPoint(x: -360, y: 566), .rightTwoThirds),
            (CGPoint(x: -120, y: 566), .rightThird),
        ]
        for (point, placement) in destinations {
            XCTAssertEqual(DragSnap.region(at: point, on: display), placement.region, "Pointer at \(point)")
        }
        XCTAssertNil(DragSnap.region(at: CGPoint(x: -600, y: 200), on: display))
        XCTAssertNil(DragSnap.region(at: CGPoint(x: -1103, y: -120), on: display))
        XCTAssertNil(DragSnap.region(at: CGPoint(x: -600, y: -159), on: display))
        XCTAssertNil(DragSnap.region(at: CGPoint(x: 4, y: 200), on: display))
    }

    func testDragSnapTargetsStayBoundedOnWideDisplays() {
        let display = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 144, y: 144), on: display), Placement.topLeft.region)
        XCTAssertNil(DragSnap.region(at: CGPoint(x: 145, y: 144), on: display))
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 1500, y: 56), on: display), Placement.fill.region)
        XCTAssertNil(DragSnap.region(at: CGPoint(x: 1500, y: 57), on: display))
    }

    func testCustomDragSnapDistancesUseBothThresholdsAndTheNearestEdge() {
        let display = CGRect(x: 0, y: 0, width: 1800, height: 1000)
        let distances = DragSnapDistances(automatic: false, edge: 80, corner: 24)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 24, y: 24), on: display, distances: distances),
                       Placement.topLeft.region)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 25, y: 60), on: display, distances: distances),
                       Placement.left.region)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 60, y: 25), on: display, distances: distances),
                       Placement.fill.region)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 80, y: 250), on: display, distances: distances),
                       Placement.left.region)
        XCTAssertNil(DragSnap.region(at: CGPoint(x: 81, y: 250), on: display, distances: distances))
    }

    func testLargeCustomCornerDistanceKeepsBottomThirdsReachable() {
        let display = CGRect(x: 0, y: 0, width: 800, height: 600)
        let distances = DragSnapDistances(automatic: false, edge: 1, corner: 300)
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 107, y: 107), on: display, distances: distances),
                       Placement.topLeft.region)
        XCTAssertNil(DragSnap.region(at: CGPoint(x: 109, y: 109), on: display, distances: distances))
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 152, y: 599), on: display, distances: distances),
                       Placement.leftThird.region)
    }

    func testDraggingSnapHandlesStartsFromTheDisplayDistancesAndChangesOnlyOneZone() {
        let display = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var distances = DragSnapDistances()
        distances.resize(.corner, to: 110, on: display)
        XCTAssertFalse(distances.automatic)
        XCTAssertEqual(distances.edge, 40)
        XCTAssertEqual(distances.corner, 110)

        distances.resize(.edge, to: 275, on: display)
        XCTAssertEqual(distances.edge, 144)
        XCTAssertEqual(distances.corner, 110)
        distances.resize(.edge, to: -20, on: display)
        XCTAssertEqual(distances.edge, 1)
    }

    func testDragSnapUsesVerticalThirdsOnPortraitDisplays() {
        let display = CGRect(x: 1440, y: 120, width: 800, height: 1200)
        for (row, y) in [320.0, 720.0, 1120.0].enumerated() {
            let third = Region(x: 0, y: Double(row) / 3, width: 1, height: 1.0 / 3)
            XCTAssertEqual(DragSnap.region(at: CGPoint(x: 1474, y: y), on: display), third)
            XCTAssertEqual(DragSnap.region(at: CGPoint(x: 2206, y: y), on: display), third)
        }
        XCTAssertEqual(DragSnap.region(at: CGPoint(x: 1840, y: 1315), on: display), Placement.bottom.region)
    }

    func testSnapRequiresWindowMovementRatherThanAContentDragOrResize() {
        let frame = CGRect(x: 300, y: 200, width: 640, height: 480)
        let start = CGPoint(x: 500, y: 215)
        let drop = CGPoint(x: 100, y: 315)
        XCTAssertTrue(DragSnap.movedWindow(from: frame, to: frame.offsetBy(dx: -320, dy: 100),
                                           pointerStart: start, pointer: drop))
        XCTAssertFalse(DragSnap.movedWindow(from: frame, to: frame, pointerStart: start, pointer: drop))
        XCTAssertFalse(DragSnap.movedWindow(from: frame, to: frame.insetBy(dx: -300, dy: -100),
                                            pointerStart: start, pointer: drop))
        XCTAssertFalse(DragSnap.movedWindow(from: frame, to: frame.offsetBy(dx: 320, dy: -100),
                                            pointerStart: start, pointer: drop))
    }

    func testFreshPreferencesTileFlushAndPreserveSavedSettings() async throws {
        try await MainActor.run {
            let suite = "com.motomatic.windowthrow.tests.\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }

            let preferences = Preferences(defaults: defaults)
            XCTAssertEqual(preferences.data.margins, WindowMargins())
            XCTAssertFalse(preferences.data.snapOnDrag)
            XCTAssertTrue(preferences.data.dragSnapDistances.automatic)

            let display = CGRect(x: -1280, y: -80, width: 1280, height: 800)
            let left = Placement.left.region.frame(in: display, margins: preferences.data.margins)
            let right = Placement.right.region.frame(in: display, margins: preferences.data.margins)
            XCTAssertEqual(left, CGRect(x: -1280, y: -80, width: 640, height: 800))
            XCTAssertEqual(right, CGRect(x: -640, y: -80, width: 640, height: 800))

            preferences.data.margins = WindowMargins(legacyGap: 12)
            preferences.data.snapOnDrag = true
            preferences.data.dragSnapDistances = DragSnapDistances(automatic: false, edge: 72, corner: 119)
            preferences.data.lastGrid = GridSize(columns: 8, rows: 9)
            let restored = Preferences(defaults: defaults)
            XCTAssertEqual(restored.data.margins, WindowMargins(legacyGap: 12))
            XCTAssertTrue(restored.data.snapOnDrag)
            XCTAssertEqual(restored.data.dragSnapDistances, preferences.data.dragSnapDistances)
            XCTAssertEqual(restored.data.openingGrid, GridSize(columns: 8, rows: 9))
            restored.data.resetGridOnOpen = true
            XCTAssertEqual(Preferences(defaults: defaults).data.openingGrid, GridSize())
        }
    }

    func testMigratingLegacyPreferencesPreservesGesturesAndLayout() async throws {
        try await MainActor.run {
            struct Legacy: Encodable {
                let bindings: [BindingRule]
                let grid = GridSize(columns: 9, rows: 5)
                let gap = 17.0
                let gesturesEnabled = false
            }
            let gesture = Gesture(fingers: 4, motion: .left, modifiers: .option)
            let saved = Legacy(bindings: [BindingRule(trigger: .trackpad(gesture), command: .nextDisplay)])
            let data = try JSONDecoder().decode(Preferences.Data.self, from: JSONEncoder().encode(saved))
            XCTAssertEqual(data.bindings, saved.bindings)
            XCTAssertFalse(data.gesturesEnabled)
            XCTAssertEqual(data.openingGrid, saved.grid)
            XCTAssertEqual(data.margins, WindowMargins(legacyGap: saved.gap))
            XCTAssertTrue(data.showMenuBarIcon)
            XCTAssertTrue(data.showPlacementPreview)
            XCTAssertFalse(data.snapOnDrag)
            XCTAssertEqual(data.dragSnapDistances, DragSnapDistances())
            XCTAssertFalse(data.cycleDisplays)
            let encoded = try JSONEncoder().encode(data)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            XCTAssertEqual(fields["gap"] as? Double, saved.gap)
        }
    }

    func testNewBundleDomainImportsPreferencesOnlyOnce() async throws {
        try await MainActor.run {
            let suite = "com.motomatic.windowthrow.tests.\(UUID())"
            let previousSuite = "\(suite).previous"
            let previous = try XCTUnwrap(UserDefaults(suiteName: previousSuite))
            let current = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer {
                previous.removePersistentDomain(forName: previousSuite)
                current.removePersistentDomain(forName: suite)
            }

            let original = Preferences(defaults: previous)
            original.data.bindings = BindingRule.suggestions
            original.data.lastGrid = GridSize(columns: 8, rows: 7)
            original.data.margins = WindowMargins(legacyGap: 14)
            original.data.snapOnDrag = true

            let imported = Preferences(defaults: current, legacyDomain: previousSuite)
            XCTAssertEqual(imported.data.bindings, original.data.bindings)
            XCTAssertEqual(imported.data.openingGrid, original.data.openingGrid)
            XCTAssertEqual(imported.data.margins, original.data.margins)
            XCTAssertTrue(imported.data.snapOnDrag)

            original.data.lastGrid = GridSize(columns: 2, rows: 2)
            XCTAssertEqual(Preferences(defaults: current, legacyDomain: previousSuite).data.openingGrid,
                           GridSize(columns: 8, rows: 7))
            imported.data.snapOnDrag = false
            XCTAssertFalse(Preferences(defaults: current, legacyDomain: previousSuite).data.snapOnDrag)
            XCTAssertTrue(Preferences(defaults: previous).data.snapOnDrag)
        }
    }

    @MainActor
    func testGridSubdivisionKeepsSelectionAndAppliesHigherPrecision() {
        let selection = GridSelection(size: GridSize(), windowName: "Test", displayName: "Display")
        let original = selection.region
        selection.togglePrecision()
        XCTAssertEqual(selection.size, GridSize(columns: 12, rows: 8))
        XCTAssertEqual(selection.region, original)
        selection.last.column += 1
        XCTAssertEqual(selection.region.width, 7.0 / 12)
        selection.togglePrecision()
        XCTAssertEqual(selection.region.width, 4.0 / 6)
    }

    func testDistinctInputsCanShareCustomPlacementAfterSaving() throws {
        let command = Command.custom(Region(x: 0, y: 0, width: 0.5, height: 0.75))
        let rules = [
            BindingRule(trigger: .keyboard(Shortcut(key: 12, modifiers: .control, label: "Q")), command: command),
            BindingRule(trigger: .trackpad(Gesture(fingers: 4, motion: .spread, modifiers: .option)), command: command)
        ]
        XCTAssertEqual(try JSONDecoder().decode([BindingRule].self, from: JSONEncoder().encode(rules)), rules)
    }

    func testSuggestionsSkipAssignedInputsAndKeepAlternativeBindingsForTheSameAction() throws {
        let keyboardDefaults = BindingRule.defaults.filter { !$0.trigger.isGesture }
        let suggestions = BindingRule.suggestions.filter { !$0.trigger.isGesture }
        let unused = try XCTUnwrap(suggestions.first { $0.command == .place(.bottom) })
        let original = BindingRule(trigger: unused.trigger, command: .undo)
        let existing = keyboardDefaults + [original]

        let available = BindingRule.available(suggestions + [unused], excluding: existing)
        XCTAssertEqual(Set(available.map(\.trigger)).count, available.count)
        XCTAssertTrue(Set(available.map(\.trigger)).isDisjoint(with: existing.map(\.trigger)))
        XCTAssertFalse(available.contains { $0.command == .place(.bottom) })
        XCTAssertTrue(available.contains { $0.command == .nextDisplay })

        let gestures = BindingRule.suggestions.filter(\.trigger.isGesture)
        let availableGestures = BindingRule.available(gestures, excluding: BindingRule.defaults)
        XCTAssertTrue(availableGestures.contains { $0.command == .place(.fill) })
    }

    func testDirectionalGestureTriggersOnceAndKeepsExactModifiers() {
        let gesture = Gesture(fingers: 3, motion: .upLeft, modifiers: .option)
        var recognizer = GestureRecognizer()
        XCTAssertNil(recognizer.read(frame(time: 0), matching: [gesture]))
        XCTAssertEqual(recognizer.read(frame(time: 0.13, x: -0.14, y: 0.10), matching: [gesture]), gesture)
        XCTAssertNil(recognizer.read(frame(time: 0.2, x: -0.2, y: 0.2), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.25, fingers: 0), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.3, modifiers: []), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.4, x: -0.15, y: 0.15, modifiers: []), matching: [gesture]))
    }

    func testUnassignedTwoFingerMotionDoesNotBlockAThreeFingerSwipe() {
        let gesture = Gesture(fingers: 3, motion: .left, modifiers: .option)
        var recognizer = GestureRecognizer()

        XCTAssertNil(recognizer.read(frame(time: 0, fingers: 2), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.08, x: 0.1, fingers: 2), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.10, x: 0.1, contacts: 8), matching: [gesture]))
        XCTAssertEqual(recognizer.read(frame(time: 0.22, x: -0.04, contacts: 8), matching: [gesture]), gesture)
    }

    func testLiftingAFourthFingerDoesNotStartAThreeFingerGesture() {
        let gesture = Gesture(fingers: 3, motion: .left, modifiers: .option)
        var recognizer = GestureRecognizer()

        XCTAssertNil(recognizer.read(frame(time: 0, fingers: 4), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.08, fingers: 3, contacts: 8), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.18, x: -0.16, fingers: 3, contacts: 8), matching: [gesture]))
    }

    func testModifierCanBePressedAfterFingersLandButBeforeTheSwipeStarts() {
        let gesture = Gesture(fingers: 3, motion: .right, modifiers: .option)
        var recognizer = GestureRecognizer()

        XCTAssertNil(recognizer.read(frame(time: 0, modifiers: []), matching: [gesture]))
        XCTAssertNil(recognizer.read(frame(time: 0.05), matching: [gesture]))
        XCTAssertEqual(recognizer.read(frame(time: 0.16, x: 0.13), matching: [gesture]), gesture)
    }

    func testPinchAndTapRejectAChangedContactSetOrModestDrag() {
        let pinch = Gesture(fingers: 3, motion: .pinch, modifiers: .option)
        let tap = Gesture(fingers: 3, motion: .tap, modifiers: .option)
        var recognizer = GestureRecognizer()
        XCTAssertNil(recognizer.read(frame(time: 0), matching: [pinch]))
        XCTAssertNil(recognizer.read(frame(time: 0.1, radius: 0.03, contacts: 8), matching: [pinch]))
        XCTAssertEqual(recognizer.read(frame(time: 0.2, radius: 0.08, contacts: 8), matching: [pinch]), nil)
        _ = recognizer.read(frame(time: 0.3, fingers: 0), matching: [pinch])
        _ = recognizer.read(frame(time: 0.4), matching: [pinch])
        XCTAssertEqual(recognizer.read(frame(time: 0.5, radius: 0.05), matching: [pinch]), pinch)
        _ = recognizer.read(frame(time: 0.6, fingers: 0), matching: [tap])
        _ = recognizer.read(frame(time: 0.7), matching: [tap])
        _ = recognizer.read(frame(time: 0.8, x: 0.04), matching: [tap])
        XCTAssertNil(recognizer.read(frame(time: 0.84, fingers: 0), matching: [tap]))
        _ = recognizer.read(frame(time: 1), matching: [tap])
        _ = recognizer.read(frame(time: 1.08, fingers: 2), matching: [tap])
        XCTAssertEqual(recognizer.read(frame(time: 1.10, fingers: 0), matching: [tap]), tap)
    }

    private func frame(time: Double, x: Double = 0, y: Double = 0, radius: Double = 0.10,
                       fingers: Int = 3, contacts: UInt64 = 7, modifiers: Modifiers = .option) -> TouchFrame {
        TouchFrame(fingers: fingers, contacts: contacts, center: CGPoint(x: x, y: y),
                   radius: radius, timestamp: time, modifiers: modifiers)
    }
}
