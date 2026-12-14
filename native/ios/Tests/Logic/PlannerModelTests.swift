import CoreGraphics
import Foundation
import Testing

private func golden(_ name: String) throws -> Data {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../test/fixtures/api/\(name).json")
        .standardized
    return try Data(contentsOf: url)
}

/// 100 points per degree, y growing with latitude: easy to reason about in tests.
private struct FakeProjection: PlannerProjection {
    func point(for coordinate: LngLat) -> CGPoint {
        CGPoint(x: coordinate.lng * 100, y: coordinate.lat * 100)
    }

    func coordinate(at point: CGPoint) -> LngLat {
        LngLat(lng: point.x / 100, lat: point.y / 100)
    }
}

private let projection = FakeProjection()

private func ll(_ lng: Double, _ lat: Double) -> LngLat { LngLat(lng: lng, lat: lat) }

@MainActor
private final class FakePreviewAPI: PlannerPreviewing, @unchecked Sendable {
    var result: Result<PlannerPreview, Error> = .success(PlannerPreview(route: [], distanceMeters: nil, elevationGainMeters: nil))
    private(set) var requests: [[LngLat]] = []

    func preview(sport: String, waypoints: [LngLat]) async throws -> PlannerPreview {
        requests.append(waypoints)
        return try result.get()
    }
}

@Suite("Planner decoding")
struct PlannerDecodingTests {
    @Test("decodes the preview golden")
    func preview() throws {
        let preview = try PlannerPreview.decode(golden("planned_route_preview"))
        #expect(preview.route == [ll(2.35, 48.85), ll(2.36, 48.86)])
        #expect(preview.distanceMeters == 1234)
        #expect(preview.elevationGainMeters == 42)
    }

    @Test("reads the message of an error envelope")
    func envelope() throws {
        let error = try #require(PlannerRequestError(status: 404, data: golden("error_not_found")))
        #expect(error.code == "not_found")
        #expect(error.message == "Cet élément est introuvable.")
    }
}

@Suite("Planner hit tests")
struct PlannerHitTestTests {
    private let route = [ll(0, 0), ll(1, 0), ll(1, 1)]

    @Test("a point within 18 pt of the line is on it")
    func onLine() {
        #expect(PlannerHitTest.isOnLine(CGPoint(x: 50, y: 17.9), route: route, projection: projection))
        #expect(PlannerHitTest.isOnLine(CGPoint(x: 117, y: 50), route: route, projection: projection))
    }

    @Test("a point 18 pt or more from the line is off it")
    func offLine() {
        #expect(!PlannerHitTest.isOnLine(CGPoint(x: 50, y: 18.1), route: route, projection: projection))
        #expect(!PlannerHitTest.isOnLine(CGPoint(x: 50, y: 60), route: route, projection: projection))
    }

    @Test("distance past a segment end is measured to the end, not the extended line")
    func clampedToSegment() {
        let distance = PlannerHitTest.distance(from: CGPoint(x: -30, y: -40), toLine: route, projection: projection)
        #expect(abs(distance - 50) < 0.001)
    }

    @Test("no line with fewer than two points")
    func noLine() {
        #expect(!PlannerHitTest.isOnLine(.zero, route: [ll(0, 0)], projection: projection))
    }

    @Test("a handle answers within its 48 pt hit area, the nearest first")
    func handles() {
        let waypoints = [ll(0, 0), ll(0.3, 0)]
        #expect(PlannerHitTest.handle(at: CGPoint(x: 0, y: 23), waypoints: waypoints, projection: projection) == 0)
        #expect(PlannerHitTest.handle(at: CGPoint(x: 20, y: 0), waypoints: waypoints, projection: projection) == 1)
        #expect(PlannerHitTest.handle(at: CGPoint(x: 0, y: 25), waypoints: waypoints, projection: projection) == nil)
    }
}

@Suite("PlannerModel")
@MainActor
struct PlannerModelTests {
    private let api = FakePreviewAPI()

    private func model(_ waypoints: [LngLat] = []) -> PlannerModel {
        let model = PlannerModel(api: api, debounce: .zero)
        waypoints.forEach(model.add)
        return model
    }

    // MARK: Edits and history

    @Test("adding appends at the end, undo and redo walk it back and forth")
    func add() {
        let model = model()
        model.add(ll(1, 1))
        model.add(ll(2, 2))
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])

        model.undo()
        #expect(model.waypoints == [ll(1, 1)])
        #expect(model.canRedo)
        model.redo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
        #expect(!model.canRedo)
    }

    @Test("moving replaces one waypoint and is undoable")
    func move() {
        let model = model([ll(1, 1), ll(2, 2)])
        model.move(1, to: ll(3, 3))
        #expect(model.waypoints == [ll(1, 1), ll(3, 3)])
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
    }

    @Test("inserting puts the waypoint at the index and is undoable")
    func insert() {
        let model = model([ll(1, 1), ll(3, 3)])
        model.insert(ll(2, 2), at: 1)
        #expect(model.waypoints == [ll(1, 1), ll(2, 2), ll(3, 3)])
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(3, 3)])
    }

    @Test("deleting removes the waypoint, deselects it and is undoable")
    func remove() {
        let model = model([ll(1, 1), ll(2, 2), ll(3, 3)])
        model.select(1)
        model.remove(1)
        #expect(model.waypoints == [ll(1, 1), ll(3, 3)])
        #expect(model.selectedIndex == nil)
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2), ll(3, 3)])
    }

    @Test("clearing empties the plan and undo brings it all back")
    func clear() {
        let model = model([ll(1, 1), ll(2, 2)])
        model.clear()
        #expect(model.waypoints.isEmpty)
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
    }

    @Test("an edit that changes nothing leaves the history alone")
    func noop() {
        let model = model()
        model.clear()
        #expect(!model.canUndo)
        model.add(ll(1, 1))
        model.move(0, to: ll(1, 1))
        model.undo()
        #expect(model.waypoints.isEmpty)
    }

    @Test("a GPX import replaces the waypoints and is undoable")
    func importGPX() {
        let model = model([ll(1, 1)])
        model.importWaypoints([ll(5, 5), ll(6, 6), ll(7, 7)])
        #expect(model.waypoints == [ll(5, 5), ll(6, 6), ll(7, 7)])
        model.undo()
        #expect(model.waypoints == [ll(1, 1)])
    }

    @Test("a fresh edit after an undo drops the redo branch")
    func redoDropped() {
        let model = model([ll(1, 1), ll(2, 2)])
        model.undo()
        model.add(ll(9, 9))
        #expect(!model.canRedo)
        #expect(model.waypoints == [ll(1, 1), ll(9, 9)])
    }

    @Test("the history keeps the last 50 edits, like the web planner")
    func historyLimit() {
        let model = model()
        for i in 0..<60 { model.add(ll(Double(i), 0)) }
        for _ in 0..<60 { model.undo() }
        #expect(model.waypoints.count == 10)
        #expect(!model.canUndo)
    }

    @Test("undo and redo are no-ops on an empty history")
    func emptyHistory() {
        let model = model()
        model.undo()
        model.redo()
        #expect(model.waypoints.isEmpty)
    }

    // MARK: Insertion slot

    @Test("the insertion slot brackets the touch between the waypoints along the route")
    func insertionIndex() async {
        api.result = .success(PlannerPreview(
            route: (0...10).map { ll(Double($0), 0) }, distanceMeters: 1000, elevationGainMeters: 0
        ))
        let model = model([ll(0, 0), ll(5, 0), ll(10, 0)])
        await model.settle()

        #expect(model.insertionIndex(for: ll(2, 0.1)) == 1)
        #expect(model.insertionIndex(for: ll(7, -0.1)) == 2)
    }

    @Test("without a route the insertion slot is the end")
    func insertionWithoutRoute() {
        let model = model([ll(0, 0), ll(5, 0)])
        #expect(model.insertionIndex(for: ll(2, 0)) == 2)
    }

    // MARK: Gestures

    @Test("a long press on the map adds a waypoint at the end")
    func longPress() {
        let model = model([ll(0, 0)])
        #expect(model.longPress(at: CGPoint(x: 300, y: 300), projection: projection))
        #expect(model.waypoints == [ll(0, 0), ll(3, 3)])
    }

    @Test("a long press on a handle is ignored")
    func longPressOnHandle() {
        let model = model([ll(0, 0)])
        #expect(!model.longPress(at: CGPoint(x: 10, y: 10), projection: projection))
        #expect(model.waypoints == [ll(0, 0)])
    }

    @Test("tapping the line inserts a waypoint in its slot")
    func tapLine() async {
        api.result = .success(PlannerPreview(
            route: (0...10).map { ll(Double($0), 0) }, distanceMeters: 1000, elevationGainMeters: 0
        ))
        let model = model([ll(0, 0), ll(10, 0)])
        await model.settle()

        #expect(model.tapMap(at: CGPoint(x: 400, y: 10), projection: projection))
        #expect(model.waypoints == [ll(0, 0), ll(4, 0.1), ll(10, 0)])
    }

    @Test("tapping the map off the line deselects")
    func tapOff() async {
        api.result = .success(PlannerPreview(
            route: [ll(0, 0), ll(10, 0)], distanceMeters: 1000, elevationGainMeters: 0
        ))
        let model = model([ll(0, 0), ll(10, 0)])
        await model.settle()
        model.select(0)

        #expect(!model.tapMap(at: CGPoint(x: 400, y: 300), projection: projection))
        #expect(model.selectedIndex == nil)
        #expect(model.waypoints.count == 2)
    }

    @Test("tapping a handle selects it, tapping it again deselects")
    func select() {
        let model = model([ll(0, 0), ll(1, 1)])
        model.select(1)
        #expect(model.selectedIndex == 1)
        model.select(1)
        #expect(model.selectedIndex == nil)
    }

    @Test("an undo that removes the selected waypoint deselects")
    func undoDeselects() {
        let model = model([ll(0, 0), ll(1, 1)])
        model.select(1)
        model.undo()
        #expect(model.selectedIndex == nil)
    }

    // MARK: Dragging

    @Test("dragging a middle handle draws the rubber band from both neighbours to the finger")
    func rubberBandMiddle() {
        let model = model([ll(0, 0), ll(1, 1), ll(2, 2)])
        model.drag(1, to: CGPoint(x: 150, y: 50), projection: projection)
        #expect(model.rubberBand == [ll(0, 0), ll(1.5, 0.5), ll(2, 2)])
        #expect(model.handlePosition(1) == ll(1.5, 0.5))
        #expect(model.waypoints[1] == ll(1, 1))
    }

    @Test("the end handles have one neighbour")
    func rubberBandEnds() {
        let model = model([ll(0, 0), ll(1, 1)])
        model.drag(0, to: CGPoint(x: 50, y: 0), projection: projection)
        #expect(model.rubberBand == [ll(0.5, 0), ll(1, 1)])
        model.drag(1, to: CGPoint(x: 200, y: 0), projection: projection)
        #expect(model.rubberBand == [ll(0, 0), ll(2, 0)])
    }

    @Test("a lone waypoint has no rubber band")
    func rubberBandAlone() {
        let model = model([ll(0, 0)])
        model.drag(0, to: CGPoint(x: 50, y: 0), projection: projection)
        #expect(model.rubberBand == nil)
    }

    @Test("releasing a drag moves the waypoint, undoably, and refetches the preview")
    func endDrag() async {
        let model = model([ll(0, 0), ll(1, 1)])
        await model.settle()
        let before = api.requests.count

        model.drag(1, to: CGPoint(x: 150, y: 150), projection: projection)
        await model.settle()
        #expect(api.requests.count == before)

        model.endDrag(1, at: CGPoint(x: 200, y: 200), projection: projection)
        #expect(model.rubberBand == nil)
        #expect(model.waypoints == [ll(0, 0), ll(2, 2)])
        await model.settle()
        #expect(api.requests.last == [ll(0, 0), ll(2, 2)])

        model.undo()
        #expect(model.waypoints == [ll(0, 0), ll(1, 1)])
    }

    @Test("a cancelled drag leaves the waypoints alone")
    func cancelDrag() {
        let model = model([ll(0, 0), ll(1, 1)])
        model.drag(1, to: CGPoint(x: 150, y: 150), projection: projection)
        model.cancelDrag()
        #expect(model.rubberBand == nil)
        #expect(model.waypoints == [ll(0, 0), ll(1, 1)])
    }

    // MARK: Preview

    @Test("two waypoints fetch a preview; the route and distance show in the summary")
    func preview() async {
        api.result = .success(PlannerPreview(route: [ll(0, 0), ll(1, 1)], distanceMeters: 12_345, elevationGainMeters: 80))
        let model = model([ll(0, 0)])
        await model.settle()
        #expect(api.requests.isEmpty)
        #expect(model.summary == "1 point")

        model.add(ll(1, 1))
        await model.settle()
        #expect(api.requests == [[ll(0, 0), ll(1, 1)]])
        #expect(model.route == [ll(0, 0), ll(1, 1)])
        #expect(model.summary == "2 points · 12,3 km")
    }

    @Test("dropping below two waypoints clears the route")
    func previewCleared() async {
        api.result = .success(PlannerPreview(route: [ll(0, 0), ll(1, 1)], distanceMeters: 1000, elevationGainMeters: 0))
        let model = model([ll(0, 0), ll(1, 1)])
        await model.settle()
        model.remove(1)
        await model.settle()
        #expect(model.route.isEmpty)
        #expect(model.summary == "1 point")
    }

    @Test("a failed preview shows the server's message")
    func previewError() async {
        api.result = .failure(PlannerRequestError(status: 422, code: "no_route", message: "Aucun itinéraire possible."))
        let model = model([ll(0, 0), ll(1, 1)])
        await model.settle()
        #expect(model.errorMessage == "Aucun itinéraire possible.")

        api.result = .success(PlannerPreview(route: [ll(0, 0), ll(1, 1)], distanceMeters: 1000, elevationGainMeters: 0))
        model.add(ll(2, 2))
        await model.settle()
        #expect(model.errorMessage == nil)
    }

    @Test("the summary for an empty plan")
    func emptySummary() {
        #expect(model().summary == "Aucun point")
    }
}

@Suite("NativePlannerSwitch")
struct NativePlannerSwitchTests {
    private let base = URL(string: "http://localhost:3000")!

    @Test("opens the new-route page only when switched on")
    func opens() {
        #expect(NativePlannerSwitch.opens(base.appending(path: "planned_routes/new"), enabled: true))
        #expect(!NativePlannerSwitch.opens(base.appending(path: "planned_routes/new"), enabled: false))
        #expect(!NativePlannerSwitch.opens(base.appending(path: "planned_routes/3/edit"), enabled: true))
        #expect(!NativePlannerSwitch.opens(base.appending(path: "planned_routes"), enabled: true))
    }
}
