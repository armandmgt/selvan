import Foundation

enum APIError: Error, Equatable {
    /// The session is gone; the app has already signed out locally.
    case unauthenticated
    /// The server answered 426; the app already shows the update screen.
    case upgradeRequired
    case invalidResponse
}

/// The one HTTP client every native screen uses. Attaches the bearer token and
/// the `Selvan-iOS/<build>` user agent the server keys 426s on. On a 401 it
/// re-exchanges the webview cookie once and retries; a second 401 signs out.
actor APIClient {
    struct Events: Sendable {
        var signedOut: @Sendable () async -> Void
        var upgradeRequired: @Sendable () async -> Void
    }

    let baseURL: URL
    private let session: URLSession
    private let store: TokenStore
    private let exchanger: SessionExchanger
    private let userAgent: String
    private let events: Events

    init(
        baseURL: URL,
        session: URLSession,
        store: TokenStore,
        exchanger: SessionExchanger,
        userAgent: String,
        events: Events
    ) {
        self.baseURL = baseURL
        self.session = session
        self.store = store
        self.exchanger = exchanger
        self.userAgent = userAgent
        self.events = events
    }

    /// A request for `path` under the server root, asking for JSON.
    nonisolated func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// `DELETE /session` once, without the 401 re-exchange or following the
    /// redirect to the sign-in page. Failures are ignored.
    func endSession() async {
        var request = request("session")
        request.httpMethod = "DELETE"
        _ = try? await send(request, token: store.read(), delegate: NoRedirects())
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let token = store.read()
        var (data, response) = try await send(request, token: token)

        if response.statusCode == 401 {
            switch await exchanger.exchange(staleToken: token) {
            case .token(let fresh):
                (data, response) = try await send(request, token: fresh)
                if response.statusCode == 401 {
                    await events.signedOut()
                    throw APIError.unauthenticated
                }
            case .cookieRejected:
                await events.signedOut()
                throw APIError.unauthenticated
            case .upgradeRequired:
                await events.upgradeRequired()
                throw APIError.upgradeRequired
            case .failed:
                break
            }
        }

        if response.statusCode == 426 {
            await events.upgradeRequired()
            throw APIError.upgradeRequired
        }
        return (data, response)
    }

    private func send(_ request: URLRequest, token: String?, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        // Bearer only: the webview cookie must not ride along.
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        return (data, http)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
