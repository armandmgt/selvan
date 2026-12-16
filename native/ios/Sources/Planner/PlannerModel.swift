import CoreGraphics
import Foundation
import Observation

/// A position as the planner JSON carries it: `[lng, lat]`.
struct LngLat: Equatable, Sendable {
    var lng: Double
    var lat: Double

    init(lng: Double, lat: Double) {
        self.lng = lng
        self.lat = lat
    }

    init?(pair: [Double]) {
        guard pair.count >= 2 else { return nil }
        self.init(lng: pair[0], lat: pair[1])
    }

    var pair: [Double] { [lng, lat] }
}

/// The seam between the planner and the map: where a coordinate sits on screen
/// and back. The live map implements it; tests use a linear fake.
protocol PlannerProjection {
    func point(for coordinate: LngLat) -> CGPoint
    func coordinate(at point: CGPoint) -> LngLat
}

/// `POST /planned_routes/preview.json` (docs/native-json-api.md).
struct PlannerPreview: Equatable, Sendable {
    let route: [LngLat]
    /// Metres.
    let distanceMeters: Double?
    let elevationGainMeters: Double?
    var elevationSamples: [RouteElevationSample] = []

    private struct Body: Decodable {
        let coordinates: [[Double]]
        let distanceMeters: Double?
        let elevationGainMeters: Double?
        let elevationSamples: [[Double]]?
    }

    static func decode(_ data: Data) throws -> PlannerPreview {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let body = try decoder.decode(Body.self, from: data)
        return PlannerPreview(
            route: body.coordinates.compactMap(LngLat.init(pair:)),
            distanceMeters: body.distanceMeters,
            elevationGainMeters: body.elevationGainMeters,
            elevationSamples: (body.elevationSamples ?? []).compactMap(RouteElevationSample.init(pair:))
        )
    }
}

/// A non-2xx answer in the `{ "error": { "code", "message" } }` envelope.
struct PlannerRequestError: Error, Equatable {
    let status: Int
    let code: String
    let message: String

    init(status: Int, code: String, message: String) {
        self.status = status
        self.code = code
        self.message = message
    }

    init?(status: Int, data: Data) {
        struct Envelope: Decodable {
            struct Body: Decodable {
                let code: String
                let message: String
            }
            let error: Body
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        self.init(status: status, code: envelope.error.code, message: envelope.error.message)
    }
}

protocol PlannerPreviewing: Sendable {
    func preview(sport: String, waypoints: [LngLat]) async throws -> PlannerPreview
}

extension APIClient: PlannerPreviewing {
    func preview(sport: String, waypoints: [LngLat]) async throws -> PlannerPreview {
        var request = request("planned_routes/preview.json")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "sport": sport,
            "waypoints": waypoints.map(\.pair),
        ])
        let (data, response) = try await data(for: request)
        guard response.statusCode == 200 else {
            throw PlannerRequestError(status: response.statusCode, data: data)
                ?? HTTPStatusError(status: response.statusCode)
        }
        return try PlannerPreview.decode(data)
    }
}

/// Screen-space hit tests, in points, so they behave the same at every zoom.
enum PlannerHitTest {
    /// Finger-sized: the web uses 8 px around a 5 px line; a thumb needs more.
    static let lineTolerance: CGFloat = 18
    static let handleDiameter: CGFloat = 26
    static let handleHitSize: CGFloat = 48

    static func distance(from point: CGPoint, toLine route: [LngLat], projection: PlannerProjection) -> CGFloat {
        guard route.count >= 2 else { return .infinity }
        let points = route.map(projection.point(for:))
        return zip(points, points.dropFirst())
            .map { segmentDistance(point, $0, $1) }
            .min() ?? .infinity
    }

    static func isOnLine(_ point: CGPoint, route: [LngLat], projection: PlannerProjection) -> Bool {
        distance(from: point, toLine: route, projection: projection) < lineTolerance
    }

    /// The waypoint whose hit area holds `point`, the nearest when they overlap.
    static func handle(at point: CGPoint, waypoints: [LngLat], projection: PlannerProjection) -> Int? {
        waypoints.indices
            .map { ($0, hypot(projection.point(for: waypoints[$0]).x - point.x, projection.point(for: waypoints[$0]).y - point.y)) }
            .filter { $0.1 <= handleHitSize / 2 }
            .min { $0.1 < $1.1 }?
            .0
    }

    private static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// The route planner's editing state, ported from `route_planner_controller.js`:
/// the waypoints, one undo/redo history over every edit, the selected handle,
/// the handle being dragged, the routed preview, and the name and sport it saves with.
@MainActor
@Observable
final class PlannerModel {
    private(set) var waypoints: [LngLat] = []
    private(set) var route: [LngLat] = []
    private(set) var distanceMeters: Double?
    private(set) var elevationGainMeters: Double?
    private(set) var elevationSamples: [RouteElevationSample] = []
    private(set) var selectedIndex: Int?
    private(set) var isRouting = false
    private(set) var errorMessage: String?
    /// The handle under the finger and where the finger is.
    private(set) var dragging: (index: Int, coordinate: LngLat)?
    private(set) var sport = "bike"
    var name = "" {
        didSet { if isNameMissing, !trimmedName.isEmpty { isNameMissing = false } }
    }
    /// Set when Enregistrer was pressed without a name, until one is typed.
    private(set) var isNameMissing = false
    /// The saved route being edited; nil until a new route is first saved.
    private(set) var routeID: Int?
    private(set) var isLoading = false
    private(set) var isImporting = false
    private(set) var isSaving = false
    /// Bumped when the waypoints arrive all at once (an opened route, a GPX),
    /// so the map frames them.
    private(set) var framingRequest = 0

    private var history: [[LngLat]] = []
    private var future: [[LngLat]] = []
    static let historyLimit = 50

    @ObservationIgnored private let api: PlannerAPI
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private var previewTask: Task<Void, Never>?

    init(api: PlannerAPI, debounce: Duration = .milliseconds(200)) {
        self.api = api
        self.debounce = debounce
    }

    var canUndo: Bool { !history.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    // MARK: Edits

    func add(_ coordinate: LngLat) {
        commit(waypoints + [coordinate])
    }

    func move(_ index: Int, to coordinate: LngLat) {
        guard waypoints.indices.contains(index) else { return }
        var next = waypoints
        next[index] = coordinate
        commit(next)
    }

    func insert(_ coordinate: LngLat, at index: Int) {
        var next = waypoints
        next.insert(coordinate, at: min(max(index, 0), next.count))
        commit(next)
    }

    func remove(_ index: Int) {
        guard waypoints.indices.contains(index) else { return }
        var next = waypoints
        next.remove(at: index)
        commit(next)
    }

    func clear() {
        commit([])
    }

    /// Replaces whatever was placed by hand, so it goes on the history too.
    func importWaypoints(_ imported: [LngLat]) {
        commit(imported)
    }

    func undo() {
        guard let previous = history.popLast() else { return }
        future.append(waypoints)
        apply(previous)
    }

    func redo() {
        guard let next = future.popLast() else { return }
        history.append(waypoints)
        apply(next)
    }

    private func commit(_ next: [LngLat]) {
        guard next != waypoints else { return }
        history.append(waypoints)
        if history.count > Self.historyLimit { history.removeFirst() }
        future.removeAll()
        apply(next)
    }

    private func apply(_ next: [LngLat]) {
        waypoints = next
        selectedIndex = nil
        schedulePreview()
    }

    func setSport(_ sport: String) {
        guard sport != self.sport else { return }
        self.sport = sport
        schedulePreview()
    }

    // MARK: Open, import, save

    /// Shows a saved route as stored: no preview until the first edit, and
    /// nothing to undo.
    func open(_ document: PlannerDocument) {
        previewTask?.cancel()
        routeID = document.id
        name = document.name
        sport = document.sport
        waypoints = document.waypoints
        route = document.route
        distanceMeters = document.distanceMeters
        elevationGainMeters = document.elevationGainMeters
        elevationSamples = document.elevationSamples
        history.removeAll()
        future.removeAll()
        selectedIndex = nil
        isRouting = false
        errorMessage = nil
        framingRequest += 1
    }

    func load(routeID: Int) async {
        isLoading = true
        defer { isLoading = false }
        do {
            open(try await api.plannedRoute(routeID))
        } catch {
            errorMessage = message(for: error, fallback: "Impossible d'ouvrir ce parcours. Réessayez dans un instant.")
        }
    }

    /// The GPX replaces the waypoints as one undoable step and names the route
    /// unless it already has a name, like the web planner.
    func importGPX(_ file: Data, filename: String) async {
        isImporting = true
        defer { isImporting = false }
        do {
            let imported = try await api.importGPX(file, filename: filename)
            importWaypoints(imported.waypoints)
            if trimmedName.isEmpty, let importedName = imported.name { name = importedName }
            framingRequest += 1
        } catch {
            errorMessage = message(for: error, fallback: "Impossible d'importer ce fichier GPX.")
        }
    }

    var canSave: Bool {
        waypoints.count >= 2 && !isRouting && !isSaving && !isImporting && !isLoading
    }

    /// Only an opened route can be kept while its edits become a new one.
    var offersSaveAsNew: Bool { routeID != nil }

    /// Creates the route, or updates the one being edited. The saved id, or nil
    /// when nothing was saved.
    func save() async -> Int? {
        let routeID = routeID
        return await persist { try await self.api.save($0, routeID: routeID) }
    }

    /// Saves the edits as a new route and leaves the opened one as it was.
    /// The new route's id, or nil when nothing was saved.
    func saveAsNew() async -> Int? {
        guard let routeID else { return nil }
        return await persist { try await self.api.saveAsNew($0, from: routeID) }
    }

    private func persist(_ send: (PlannerDraft) async throws -> PlannerSaved) async -> Int? {
        guard canSave else { return nil }
        guard !trimmedName.isEmpty else {
            isNameMissing = true
            return nil
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await send(PlannerDraft(name: trimmedName, sport: sport, waypoints: waypoints))
            routeID = saved.id
            return saved.id
        } catch {
            errorMessage = message(for: error, fallback: "Impossible d'enregistrer le parcours. Réessayez dans un instant.")
            return nil
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func message(for error: Error, fallback: String) -> String {
        (error as? PlannerRequestError)?.message ?? fallback
    }

    // MARK: Selection

    func select(_ index: Int) {
        selectedIndex = selectedIndex == index ? nil : index
    }

    // MARK: Gestures

    /// Adds a waypoint at the end unless the press is on a handle. Whether one was added.
    func longPress(at point: CGPoint, projection: PlannerProjection) -> Bool {
        guard PlannerHitTest.handle(at: point, waypoints: waypoints, projection: projection) == nil else { return false }
        add(projection.coordinate(at: point))
        return true
    }

    /// Inserts a waypoint when the tap is on the route line, deselects otherwise.
    /// Whether one was inserted.
    func tapMap(at point: CGPoint, projection: PlannerProjection) -> Bool {
        guard waypoints.count >= 2, PlannerHitTest.isOnLine(point, route: route, projection: projection) else {
            selectedIndex = nil
            return false
        }
        let coordinate = projection.coordinate(at: point)
        insert(coordinate, at: insertionIndex(for: coordinate))
        return true
    }

    func drag(_ index: Int, to point: CGPoint, projection: PlannerProjection) {
        guard waypoints.indices.contains(index) else { return }
        dragging = (index, projection.coordinate(at: point))
    }

    func endDrag(_ index: Int, at point: CGPoint, projection: PlannerProjection) {
        dragging = nil
        move(index, to: projection.coordinate(at: point))
    }

    func cancelDrag() {
        dragging = nil
    }

    /// Where handle `index` is drawn: under the finger while it's dragged.
    func handlePosition(_ index: Int) -> LngLat {
        if let dragging, dragging.index == index { return dragging.coordinate }
        return waypoints[index]
    }

    /// The dashed line from the dragged handle's neighbours to the finger.
    var rubberBand: [LngLat]? {
        guard let dragging else { return nil }
        let i = dragging.index
        var points: [LngLat] = []
        if i > 0 { points.append(waypoints[i - 1]) }
        points.append(dragging.coordinate)
        if i + 1 < waypoints.count { points.append(waypoints[i + 1]) }
        return points.count >= 2 ? points : nil
    }

    // MARK: Insertion slot

    /// Maps each waypoint and the touch onto the routed line by nearest index,
    /// then brackets the touch between two waypoints: that's where it goes.
    func insertionIndex(for coordinate: LngLat) -> Int {
        guard route.count >= 2 else { return waypoints.count }
        let touched = nearestRouteIndex(coordinate)
        let indices = waypoints.map(nearestRouteIndex)
        for i in 0..<max(indices.count - 1, 0) where touched >= indices[i] && touched <= indices[i + 1] {
            return i + 1
        }
        return waypoints.count
    }

    private func nearestRouteIndex(_ coordinate: LngLat) -> Int {
        route.indices.min { a, b in
            squaredDistance(route[a], coordinate) < squaredDistance(route[b], coordinate)
        } ?? 0
    }

    private func squaredDistance(_ a: LngLat, _ b: LngLat) -> Double {
        (a.lng - b.lng) * (a.lng - b.lng) + (a.lat - b.lat) * (a.lat - b.lat)
    }

    // MARK: Preview

    /// Waits for the preview in flight. For tests.
    func settle() async {
        await previewTask?.value
    }

    private func schedulePreview() {
        previewTask?.cancel()
        guard waypoints.count >= 2 else {
            previewTask = nil
            route = []
            distanceMeters = nil
            elevationGainMeters = nil
            elevationSamples = []
            isRouting = false
            errorMessage = nil
            return
        }
        let request = (sport: sport, waypoints: waypoints)
        let api = api
        let debounce = debounce
        isRouting = true
        previewTask = Task { [weak self] in
            do {
                try await Task.sleep(for: debounce)
                let preview = try await api.preview(sport: request.sport, waypoints: request.waypoints)
                guard !Task.isCancelled, let self else { return }
                route = preview.route
                distanceMeters = preview.distanceMeters
                elevationGainMeters = preview.elevationGainMeters
                elevationSamples = preview.elevationSamples
                errorMessage = nil
                isRouting = false
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, let self else { return }
                errorMessage = message(for: error, fallback: "Impossible de calculer l'itinéraire. Réessayez dans un instant.")
                isRouting = false
            }
        }
    }

    // MARK: Summary

    /// One line Maestro can assert on: the points and the routed distance.
    var summary: String {
        let count = waypoints.count
        guard count > 0 else { return "Aucun point" }
        let points = count == 1 ? "1 point" : "\(count) points"
        if isRouting { return "\(points) · calcul…" }
        guard count >= 2, let distanceMeters else { return points }
        let kilometres = (distanceMeters / 1000).formatted(
            .number.precision(.fractionLength(1)).locale(Locale(identifier: "fr_FR"))
        )
        return "\(points) · \(kilometres) km"
    }
}

/// What the planner opens on: a blank plan or a saved route.
enum PlannerDestination: Equatable {
    case new
    case edit(routeID: Int)
}

/// Whether `/planned_routes/new` and `/planned_routes/:id/edit` open the native
/// planner. Debug builds only: the served path configuration keeps the web
/// planner until the planner has landed on both platforms (#39).
enum NativePlannerSwitch {
    /// The launch argument / user default that turns the screen on.
    static let defaultsKey = "nativePlanner"

    static func destination(for url: URL, enabled: Bool) -> PlannerDestination? {
        guard enabled else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        switch parts.count {
        case 2 where parts == ["planned_routes", "new"]:
            return .new
        case 3 where parts[0] == "planned_routes" && parts[2] == "edit":
            return Int(parts[1]).map { .edit(routeID: $0) }
        default:
            return nil
        }
    }
}
