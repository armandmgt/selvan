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
private final class FakePlannerAPI: PlannerAPI, @unchecked Sendable {
    var result: Result<PlannerPreview, Error> = .success(PlannerPreview(route: [], distanceMeters: nil, elevationGainMeters: nil))
    var document: Result<PlannerDocument, Error> = .failure(HTTPStatusError(status: 404))
    var saved: Result<PlannerSaved, Error> = .success(PlannerSaved(id: 7))
    var imported: Result<PlannerImport, Error> = .success(PlannerImport(waypoints: [], name: nil))
    private(set) var requests: [[LngLat]] = []
    private(set) var opened: [Int] = []
    private(set) var saves: [(draft: PlannerDraft, routeID: Int?)] = []
    private(set) var copies: [(draft: PlannerDraft, routeID: Int)] = []
    private(set) var uploads: [String] = []

    func preview(sport: String, waypoints: [LngLat]) async throws -> PlannerPreview {
        requests.append(waypoints)
        return try result.get()
    }

    func plannedRoute(_ id: Int) async throws -> PlannerDocument {
        opened.append(id)
        return try document.get()
    }

    func save(_ draft: PlannerDraft, routeID: Int?) async throws -> PlannerSaved {
        saves.append((draft, routeID))
        return try saved.get()
    }

    func saveAsNew(_ draft: PlannerDraft, from routeID: Int) async throws -> PlannerSaved {
        copies.append((draft, routeID))
        return try saved.get()
    }

    func importGPX(_ file: Data, filename: String) async throws -> PlannerImport {
        uploads.append(filename)
        return try imported.get()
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
        #expect(preview.elevationSamples == [RouteElevationSample(distance: 0, altitude: 10), RouteElevationSample(distance: 1331, altitude: 20)])
    }

    @Test("decodes the show golden: waypoints, stored route and profile")
    func show() throws {
        let document = try PlannerDocument.decode(golden("planned_route_show"))
        #expect(document.id == 980190962)
        #expect(document.name == "Boucle Vincennes")
        #expect(document.sport == "bike")
        #expect(document.waypoints == [ll(2.3522, 48.8566), ll(2.4322, 48.8366)])
        #expect(document.route == [ll(2.3522, 48.8566), ll(2.39, 48.85), ll(2.4322, 48.8366)])
        #expect(document.distanceMeters == 12500)
        #expect(document.elevationGainMeters == 75)
        #expect(document.elevationSamples == [
            RouteElevationSample(distance: 0, altitude: 35),
            RouteElevationSample(distance: 6000, altitude: 60),
            RouteElevationSample(distance: 12500, altitude: 40),
        ])
    }

    @Test("decodes the id of the create and copy goldens")
    func saved() throws {
        #expect(try PlannerSaved.decode(golden("planned_route_create")) == PlannerSaved(id: 1))
        #expect(try PlannerSaved.decode(golden("planned_route_copy")).id == 1)
    }

    @Test("decodes the import golden: waypoints and the GPX's name")
    func imported() throws {
        let imported = try PlannerImport.decode(golden("planned_route_import_gpx"))
        #expect(imported.waypoints.count == 6)
        #expect(imported.waypoints.first == ll(2.3522, 48.8566))
        #expect(imported.waypoints.last == ll(2.3572, 48.8616))
        #expect(imported.name == "Boucle planifiée")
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
    private let api = FakePlannerAPI()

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

    private func destination(_ path: String, enabled: Bool = true) -> PlannerDestination? {
        NativePlannerSwitch.destination(for: base.appending(path: path), enabled: enabled)
    }

    @Test("opens the new and edit pages only when switched on")
    func destinations() {
        #expect(destination("planned_routes/new") == .new)
        #expect(destination("planned_routes/3/edit") == .edit(routeID: 3))
        #expect(destination("planned_routes/new", enabled: false) == nil)
        #expect(destination("planned_routes/3/edit", enabled: false) == nil)
    }

    @Test("leaves every other route page to the web")
    func others() {
        #expect(destination("planned_routes") == nil)
        #expect(destination("planned_routes/3") == nil)
        #expect(destination("planned_routes/abc/edit") == nil)
        #expect(destination("activities/3/edit") == nil)
    }
}

@Suite("Planner save request")
struct PlannerDraftTests {
    private let draft = PlannerDraft(name: "Boucle", sport: "gravel_ride", waypoints: [ll(2.35, 48.85), ll(2.36, 48.86)])

    @Test("a new route is a POST, an edited one a PATCH on its id")
    func endpoint() {
        #expect(draft.endpoint(routeID: nil) == ("POST", "planned_routes.json"))
        #expect(draft.endpoint(routeID: 12) == ("PATCH", "planned_routes/12.json"))
    }

    @Test("saving as a new route posts to the edited route's copy")
    func copyEndpoint() {
        #expect(draft.copyEndpoint(routeID: 12) == ("POST", "planned_routes/12/copy.json"))
    }

    @Test("the body nests name, sport and [lng, lat] waypoints under planned_route")
    func body() throws {
        struct Body: Decodable, Equatable {
            struct Route: Decodable, Equatable {
                let name: String
                let sport: String
                let waypoints: [[Double]]
            }
            let planned_route: Route
        }
        let body = try JSONDecoder().decode(Body.self, from: draft.body())
        #expect(body == Body(planned_route: .init(name: "Boucle", sport: "gravel_ride", waypoints: [[2.35, 48.85], [2.36, 48.86]])))
        let keys = try #require(JSONSerialization.jsonObject(with: draft.body()) as? [String: [String: Any]])
        #expect(keys.keys.sorted() == ["planned_route"])
        #expect(keys["planned_route"]?.keys.sorted() == ["name", "sport", "waypoints"])
    }

    @Test("the GPX goes up as the gpx_source part")
    func upload() {
        let body = String(decoding: PlannerGPXUpload.multipart(Data("<gpx/>".utf8), filename: "tour.gpx", boundary: "B"), as: UTF8.self)
        #expect(body == "--B\r\nContent-Disposition: form-data; name=\"gpx_source\"; filename=\"tour.gpx\"\r\nContent-Type: application/gpx+xml\r\n\r\n<gpx/>\r\n--B--\r\n")
    }
}

@Suite("PlannerModel: open, import, save")
@MainActor
struct PlannerPersistenceTests {
    private let api = FakePlannerAPI()

    private func model(_ waypoints: [LngLat] = []) -> PlannerModel {
        let model = PlannerModel(api: api, debounce: .zero)
        waypoints.forEach(model.add)
        return model
    }

    private var document: PlannerDocument {
        PlannerDocument(
            id: 12, name: "Boucle", sport: "gravel_ride",
            waypoints: [ll(1, 1), ll(2, 2)], route: [ll(1, 1), ll(1.5, 1.2), ll(2, 2)],
            distanceMeters: 12500, elevationGainMeters: 75,
            elevationSamples: [RouteElevationSample(distance: 0, altitude: 35), RouteElevationSample(distance: 12500, altitude: 40)]
        )
    }

    // MARK: Edit

    @Test("editing opens the stored route without a preview call, nothing to undo")
    func edit() async {
        api.document = .success(document)
        let model = model()

        await model.load(routeID: 12)
        await model.settle()

        #expect(api.opened == [12])
        #expect(api.requests.isEmpty)
        #expect(model.routeID == 12)
        #expect(model.name == "Boucle")
        #expect(model.sport == "gravel_ride")
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
        #expect(model.route == [ll(1, 1), ll(1.5, 1.2), ll(2, 2)])
        #expect(model.distanceMeters == 12500)
        #expect(model.elevationGainMeters == 75)
        #expect(model.elevationSamples.count == 2)
        #expect(!model.canUndo)
        #expect(model.framingRequest == 1)
        #expect(model.summary == "2 points · 12,5 km")
    }

    @Test("the first change to an opened route fetches a preview")
    func editThenChange() async {
        let model = model()
        model.open(document)

        model.add(ll(3, 3))
        await model.settle()

        #expect(api.requests == [[ll(1, 1), ll(2, 2), ll(3, 3)]])
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
    }

    @Test("a route that fails to open says so")
    func editFails() async {
        api.document = .failure(PlannerRequestError(status: 404, code: "not_found", message: "Cet élément est introuvable."))
        let model = model()

        await model.load(routeID: 12)

        #expect(model.errorMessage == "Cet élément est introuvable.")
        #expect(model.routeID == nil)
        #expect(!model.isLoading)
    }

    @Test("changing the sport re-routes")
    func sport() async {
        let model = model([ll(1, 1), ll(2, 2)])
        await model.settle()

        model.setSport("run")
        await model.settle()
        model.setSport("run")
        await model.settle()

        #expect(model.sport == "run")
        #expect(api.requests.count == 2)
    }

    // MARK: Import

    @Test("a GPX import replaces the hand-placed waypoints as one undo step")
    func importIsOneUndoStep() async {
        api.imported = .success(PlannerImport(waypoints: [ll(5, 5), ll(6, 6), ll(7, 7)], name: "Tour du lac"))
        let model = model([ll(1, 1), ll(2, 2)])

        await model.importGPX(Data("<gpx/>".utf8), filename: "lac.gpx")

        #expect(api.uploads == ["lac.gpx"])
        #expect(model.waypoints == [ll(5, 5), ll(6, 6), ll(7, 7)])
        #expect(model.name == "Tour du lac")
        #expect(model.framingRequest == 1)
        model.undo()
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
    }

    @Test("an import keeps a name already typed")
    func importKeepsName() async {
        api.imported = .success(PlannerImport(waypoints: [ll(5, 5), ll(6, 6)], name: "Tour du lac"))
        let model = model()
        model.name = "Ma boucle"

        await model.importGPX(Data(), filename: "lac.gpx")

        #expect(model.name == "Ma boucle")
    }

    @Test("a refused GPX shows the server's message and leaves the plan alone")
    func importFails() async {
        api.imported = .failure(PlannerRequestError(status: 422, code: "gpx_no_points", message: "Ce fichier GPX ne contient aucun point."))
        let model = model([ll(1, 1), ll(2, 2)])

        await model.importGPX(Data(), filename: "vide.gpx")

        #expect(model.errorMessage == "Ce fichier GPX ne contient aucun point.")
        #expect(model.waypoints == [ll(1, 1), ll(2, 2)])
        #expect(!model.isImporting)
    }

    // MARK: Save

    @Test("saving a new route posts its trimmed name, sport and waypoints and keeps the id")
    func saveNew() async {
        let model = model([ll(1, 1), ll(2, 2)])
        await model.settle()
        model.setSport("trail_run")
        await model.settle()
        model.name = "  Boucle  "

        let id = await model.save()

        #expect(id == 7)
        #expect(api.saves.count == 1)
        #expect(api.saves.first?.draft == PlannerDraft(name: "Boucle", sport: "trail_run", waypoints: [ll(1, 1), ll(2, 2)]))
        #expect(api.saves.first?.routeID == nil)
        #expect(model.routeID == 7)
        #expect(!model.isSaving)
    }

    @Test("saving an opened route updates it")
    func saveEdited() async {
        api.saved = .success(PlannerSaved(id: 12))
        let model = model()
        model.open(document)
        model.add(ll(3, 3))
        await model.settle()

        let id = await model.save()

        #expect(id == 12)
        #expect(api.saves.first?.routeID == 12)
        #expect(api.saves.first?.draft.waypoints == [ll(1, 1), ll(2, 2), ll(3, 3)])
    }

    @Test("without a name nothing is sent and the name is asked for")
    func saveWithoutName() async {
        let model = model([ll(1, 1), ll(2, 2)])
        await model.settle()
        model.name = "   "

        #expect(await model.save() == nil)
        #expect(api.saves.isEmpty)
        #expect(model.isNameMissing)

        model.name = "Boucle"
        #expect(!model.isNameMissing)
    }

    @Test("fewer than two waypoints can't be saved")
    func saveTooShort() async {
        let model = model([ll(1, 1)])
        model.name = "Boucle"

        #expect(!model.canSave)
        #expect(await model.save() == nil)
        #expect(api.saves.isEmpty)
    }

    @Test("a refused save shows the server's message")
    func saveFails() async {
        api.saved = .failure(PlannerRequestError(status: 422, code: "no_route", message: "Aucun itinéraire trouvé."))
        let model = model([ll(1, 1), ll(2, 2)])
        await model.settle()
        model.name = "Boucle"

        #expect(await model.save() == nil)
        #expect(model.errorMessage == "Aucun itinéraire trouvé.")
        #expect(model.routeID == nil)
    }

    // MARK: Save as a new route

    @Test("a new route doesn't offer saving as a new one; an opened route does")
    func saveAsNewOnlyWhenEditing() async {
        let model = model([ll(1, 1), ll(2, 2)])
        #expect(!model.offersSaveAsNew)

        model.open(document)

        #expect(model.offersSaveAsNew)
    }

    @Test("saving as new sends the current name, sport and waypoints to the copy and returns the new id")
    func saveAsNew() async {
        api.saved = .success(PlannerSaved(id: 31))
        let model = model()
        model.open(document)
        model.move(1, to: ll(2.5, 2.5))
        await model.settle()
        model.setSport("bike")
        await model.settle()
        model.name = " Boucle bis "

        let id = await model.saveAsNew()

        #expect(id == 31)
        #expect(api.saves.isEmpty)
        #expect(api.copies.count == 1)
        #expect(api.copies.first?.routeID == 12)
        #expect(api.copies.first?.draft == PlannerDraft(name: "Boucle bis", sport: "bike", waypoints: [ll(1, 1), ll(2.5, 2.5)]))
        #expect(!model.isSaving)
    }

    @Test("a refused save as new shows the server's message")
    func saveAsNewFails() async {
        api.saved = .failure(PlannerRequestError(status: 502, code: "routing_failed", message: "Le calcul d'itinéraire est indisponible."))
        let model = model()
        model.open(document)

        #expect(await model.saveAsNew() == nil)
        #expect(model.errorMessage == "Le calcul d'itinéraire est indisponible.")
        #expect(model.routeID == 12)
    }

    @Test("a new route can't be saved as a new one")
    func saveAsNewWithoutRoute() async {
        let model = model([ll(1, 1), ll(2, 2)])
        await model.settle()
        model.name = "Boucle"

        #expect(await model.saveAsNew() == nil)
        #expect(api.copies.isEmpty)
    }
}
