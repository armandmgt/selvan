import Foundation

/// One point of the elevation profile: metres along the route, metres of altitude.
struct RouteElevationSample: Equatable, Sendable {
    let distance: Double
    let altitude: Double

    init(distance: Double, altitude: Double) {
        self.distance = distance
        self.altitude = altitude
    }

    init?(pair: [Double]) {
        guard pair.count >= 2 else { return nil }
        self.init(distance: pair[0], altitude: pair[1])
    }
}

private func plannerDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return decoder
}

/// `GET /planned_routes/:id.json`: what the editor opens with, stored route included,
/// so opening needs no BRouter call.
struct PlannerDocument: Equatable, Sendable {
    let id: Int
    let name: String
    let sport: String
    let waypoints: [LngLat]
    let route: [LngLat]
    let distanceMeters: Double?
    let elevationGainMeters: Double?
    let elevationSamples: [RouteElevationSample]

    private struct Body: Decodable {
        let id: Int
        let name: String
        let sport: String
        let waypoints: [[Double]]
        let coordinates: [[Double]]
        let distanceMeters: Double?
        let elevationGainMeters: Double?
        let elevationSamples: [[Double]]?
    }

    static func decode(_ data: Data) throws -> PlannerDocument {
        let body = try plannerDecoder().decode(Body.self, from: data)
        return PlannerDocument(
            id: body.id,
            name: body.name,
            sport: body.sport,
            waypoints: body.waypoints.compactMap(LngLat.init(pair:)),
            route: body.coordinates.compactMap(LngLat.init(pair:)),
            distanceMeters: body.distanceMeters,
            elevationGainMeters: body.elevationGainMeters,
            elevationSamples: (body.elevationSamples ?? []).compactMap(RouteElevationSample.init(pair:))
        )
    }
}

/// The answer to a create or an update: the saved route's summary.
struct PlannerSaved: Equatable, Sendable {
    let id: Int

    private struct Body: Decodable {
        let id: Int
    }

    static func decode(_ data: Data) throws -> PlannerSaved {
        PlannerSaved(id: try plannerDecoder().decode(Body.self, from: data).id)
    }
}

/// `POST /planned_routes/import_gpx.json`: the GPX thinned to editable waypoints.
struct PlannerImport: Equatable, Sendable {
    let waypoints: [LngLat]
    let name: String?

    private struct Body: Decodable {
        let waypoints: [[Double]]
        let name: String?
    }

    static func decode(_ data: Data) throws -> PlannerImport {
        let body = try plannerDecoder().decode(Body.self, from: data)
        return PlannerImport(waypoints: body.waypoints.compactMap(LngLat.init(pair:)), name: body.name)
    }
}

/// What Enregistrer sends: a new route is a `POST`, an edited one a `PATCH`.
/// Enregistrer comme nouvel itinéraire posts it to the edited route's copy.
struct PlannerDraft: Equatable, Sendable {
    let name: String
    let sport: String
    let waypoints: [LngLat]

    func endpoint(routeID: Int?) -> (method: String, path: String) {
        guard let routeID else { return ("POST", "planned_routes.json") }
        return ("PATCH", "planned_routes/\(routeID).json")
    }

    func copyEndpoint(routeID: Int) -> (method: String, path: String) {
        ("POST", "planned_routes/\(routeID)/copy.json")
    }

    func body() throws -> Data {
        try JSONSerialization.data(
            withJSONObject: ["planned_route": ["name": name, "sport": sport, "waypoints": waypoints.map(\.pair)]],
            options: .sortedKeys
        )
    }
}

/// The `gpx_source` upload `import_gpx` reads.
enum PlannerGPXUpload {
    static func multipart(_ file: Data, filename: String, boundary: String) -> Data {
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"gpx_source\"; filename=\"\(filename.replacingOccurrences(of: "\"", with: ""))\"\r\n".utf8))
        body.append(Data("Content-Type: application/gpx+xml\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}

protocol PlannerAPI: PlannerPreviewing {
    func plannedRoute(_ id: Int) async throws -> PlannerDocument
    func save(_ draft: PlannerDraft, routeID: Int?) async throws -> PlannerSaved
    func saveAsNew(_ draft: PlannerDraft, from routeID: Int) async throws -> PlannerSaved
    func importGPX(_ file: Data, filename: String) async throws -> PlannerImport
}

extension APIClient: PlannerAPI {
    func plannedRoute(_ id: Int) async throws -> PlannerDocument {
        try PlannerDocument.decode(await plannerData(for: request("planned_routes/\(id).json"), expecting: 200))
    }

    func save(_ draft: PlannerDraft, routeID: Int?) async throws -> PlannerSaved {
        try await send(draft, to: draft.endpoint(routeID: routeID), expecting: routeID == nil ? 201 : 200)
    }

    func saveAsNew(_ draft: PlannerDraft, from routeID: Int) async throws -> PlannerSaved {
        try await send(draft, to: draft.copyEndpoint(routeID: routeID), expecting: 201)
    }

    private func send(_ draft: PlannerDraft, to endpoint: (method: String, path: String), expecting status: Int) async throws -> PlannerSaved {
        var request = request(endpoint.path)
        request.httpMethod = endpoint.method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try draft.body()
        return try PlannerSaved.decode(await plannerData(for: request, expecting: status))
    }

    func importGPX(_ file: Data, filename: String) async throws -> PlannerImport {
        let boundary = "selvan-\(UUID().uuidString)"
        var request = request("planned_routes/import_gpx.json")
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = PlannerGPXUpload.multipart(file, filename: filename, boundary: boundary)
        return try PlannerImport.decode(await plannerData(for: request, expecting: 200))
    }

    private func plannerData(for request: URLRequest, expecting status: Int) async throws -> Data {
        let (data, response) = try await data(for: request)
        guard response.statusCode == status else {
            throw PlannerRequestError(status: response.statusCode, data: data)
                ?? HTTPStatusError(status: response.statusCode)
        }
        return data
    }
}
