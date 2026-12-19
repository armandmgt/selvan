import Foundation
import Testing

/// Serialized: the URLProtocol stub is process-wide.
@Suite("AuthSession and APIClient", .serialized)
@MainActor
struct AuthSessionTests {
    private let baseURL = URL(string: "https://selvan.test")!

    private func makeSession(token: String? = "old", cookie: String? = "session_id=abc") -> (AuthSession, FakeTokenStore, FakeCookieSource) {
        let store = FakeTokenStore(token: token)
        let cookies = FakeCookieSource(cookie: cookie)
        let auth = AuthSession(baseURL: baseURL, store: store, cookies: cookies, build: "42", session: StubURLProtocol.session)
        return (auth, store, cookies)
    }

    @Test("a stored token starts signed in; none starts signed out")
    func coldStart() {
        #expect(makeSession(token: "old").0.state == .signedIn)
        #expect(makeSession(token: nil).0.state == .signedOut)
    }

    @Test("requests carry the bearer token and the build user agent, never the cookie")
    func attachesHeaders() async throws {
        let (auth, _, _) = makeSession()
        let recorder = StubURLProtocol.stub { _ in (200, Data("{}".utf8)) }

        _ = try await auth.client.data(for: auth.client.request("activities.json"))

        let request = try #require(recorder.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Selvan-iOS/42")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test("the dashboard is the root page asked for as JSON")
    func dashboardRequest() async throws {
        let (auth, _, _) = makeSession()
        let recorder = StubURLProtocol.stub { _ in (404, Data()) }

        _ = try? await auth.client.dashboard()

        let request = try #require(recorder.requests.first)
        #expect(request.url?.absoluteString == "https://selvan.test/")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test("naming an activity sends only its name and reads back the saved one")
    func nameActivityRequest() async throws {
        let (auth, _, _) = makeSession()
        let recorder = StubURLProtocol.stub { _ in (200, Data(#"{"id":7,"name":"Tour du lac"}"#.utf8)) }

        #expect(try await auth.client.nameActivity(7, "Tour du lac") == "Tour du lac")

        let request = try #require(recorder.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path == "/activities/7.json")
    }

    @Test("a 401 re-exchanges the cookie once and retries with the fresh token")
    func reExchangesOn401() async throws {
        let (auth, store, _) = makeSession()
        let recorder = StubURLProtocol.stub { request in
            if request.url?.path == "/session.json" { return (200, Data(#"{"token":"fresh"}"#.utf8)) }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer fresh" ? (200, Data()) : (401, Data())
        }

        let (_, response) = try await auth.client.data(for: auth.client.request("activities.json"))

        #expect(response.statusCode == 200)
        #expect(store.read() == "fresh")
        let exchange = try #require(recorder.requests.first { $0.url?.path == "/session.json" })
        #expect(exchange.value(forHTTPHeaderField: "Cookie") == "session_id=abc")
        #expect(exchange.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(auth.state == .signedIn)
    }

    @Test("a second 401 after the re-exchange signs out locally")
    func doubleUnauthorizedSignsOut() async throws {
        let (auth, store, cookies) = makeSession()
        StubURLProtocol.stub { request in
            request.url?.path == "/session.json" ? (200, Data(#"{"token":"fresh"}"#.utf8)) : (401, Data())
        }

        await #expect(throws: APIError.unauthenticated) {
            try await auth.client.data(for: auth.client.request("activities.json"))
        }
        #expect(auth.state == .signedOut)
        #expect(store.read() == nil)
        #expect(cookies.cleared)
    }

    @Test("concurrent 401s share one exchange")
    func concurrentUnauthorizedExchangeOnce() async throws {
        let (auth, _, _) = makeSession()
        let recorder = StubURLProtocol.stub { request in
            if request.url?.path == "/session.json" {
                try? await Task.sleep(for: .milliseconds(200))
                return (200, Data(#"{"token":"fresh"}"#.utf8))
            }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer fresh" ? (200, Data()) : (401, Data())
        }

        let client = auth.client!
        let statuses = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<5 {
                group.addTask { try await client.data(for: client.request("activities.json")).1.statusCode }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(statuses == Array(repeating: 200, count: 5))
        #expect(recorder.requests.filter { $0.url?.path == "/session.json" }.count == 1)
    }

    @Test("a 426 shows the update screen")
    func upgradeRequired() async {
        let (auth, _, _) = makeSession()
        StubURLProtocol.stub { _ in (426, Data()) }

        await #expect(throws: APIError.upgradeRequired) {
            try await auth.client.data(for: auth.client.request("activities.json"))
        }
        #expect(auth.state == .updateRequired)
    }

    @Test("signing in stores the exchanged token and switches to signed in")
    func signIn() async {
        let (auth, store, _) = makeSession(token: nil)
        StubURLProtocol.stub { _ in (200, Data(#"{"token":"fresh","user":{"id":1}}"#.utf8)) }

        #expect(await auth.signIn())
        #expect(store.read() == "fresh")
        #expect(auth.state == .signedIn)
    }

    @Test("signing in without a webview cookie stays signed out and calls nobody")
    func signInWithoutCookie() async {
        let (auth, _, _) = makeSession(token: nil, cookie: nil)
        let recorder = StubURLProtocol.stub { _ in (200, Data()) }

        #expect(await auth.signIn() == false)
        #expect(auth.state == .signedOut)
        #expect(recorder.requests.isEmpty)
    }

    @Test("a 426 on the exchange shows the update screen")
    func signInUpgradeRequired() async {
        let (auth, _, _) = makeSession(token: nil)
        StubURLProtocol.stub { _ in (426, Data()) }

        #expect(await auth.signIn() == false)
        #expect(auth.state == .updateRequired)
    }

    @Test("signing out deletes the server session once, then signs out locally")
    func signOut() async throws {
        let (auth, store, cookies) = makeSession()
        let recorder = StubURLProtocol.stub { _ in (401, Data()) }

        await auth.signOut()

        let request = try #require(recorder.requests.first)
        #expect(recorder.requests.count == 1)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/session")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(store.read() == nil)
        #expect(cookies.cleared)
        #expect(auth.state == .signedOut)
    }

    @Test("signing out still signs out locally when the server fails")
    func signOutServerError() async {
        let (auth, store, _) = makeSession()
        StubURLProtocol.stub { _ in (500, Data()) }

        await auth.signOut()

        #expect(store.read() == nil)
        #expect(auth.state == .signedOut)
    }
}

@Suite("Session exchange JSON")
struct SessionExchangeResponseTests {
    @Test("decodes the /session.json golden file")
    func decodesGolden() throws {
        let golden = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../test/fixtures/api/session_show.json")
            .standardized
        let response = try JSONDecoder().decode(SessionExchangeResponse.self, from: Data(contentsOf: golden))
        #expect(response.token == "<token>")
    }
}

// MARK: - Fakes

final class FakeTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    init(token: String?) { self.token = token }

    func read() -> String? { lock.withLock { token } }
    func write(_ token: String) { lock.withLock { self.token = token } }
    func clear() { lock.withLock { token = nil } }
}

final class FakeCookieSource: CookieSource, @unchecked Sendable {
    private let cookie: String?
    private(set) var cleared = false

    init(cookie: String?) { self.cookie = cookie }

    func cookieHeader(for url: URL) async -> String? { cookie }
    func clear() async { cleared = true }
}

/// Answers every request of `session` with the installed handler and records
/// what it saw.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) async -> (Int, Data)

    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [URLRequest] = []
        var requests: [URLRequest] { lock.withLock { seen } }
        func record(_ request: URLRequest) { lock.withLock { seen.append(request) } }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: Handler = { _ in (500, Data()) }
    nonisolated(unsafe) private static var recorder = Recorder()

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }()

    @discardableResult
    static func stub(_ handler: @escaping Handler) -> Recorder {
        lock.withLock {
            self.handler = handler
            recorder = Recorder()
            return recorder
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (handler, recorder) = Self.lock.withLock { (Self.handler, Self.recorder) }
        let request = request
        recorder.record(request)
        Task {
            let (status, data) = await handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
