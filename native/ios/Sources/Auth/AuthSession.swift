import Foundation
import Observation

enum AuthState: Equatable {
    case signedOut
    case signedIn
    /// The server answered 426: show the "update the app" screen.
    case updateRequired
}

/// Owns the bearer token, the `APIClient` and the auth state. The scene swaps
/// its root on `state`; nothing else decides that.
@MainActor
@Observable
final class AuthSession {
    static let shared: AuthSession = {
        let store = KeychainTokenStore()
        store.clearIfFreshInstall()
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return AuthSession(
            baseURL: AppConfig.baseURL,
            store: store,
            cookies: WebViewCookieSource(),
            build: build
        )
    }()

    private(set) var state: AuthState {
        didSet { if state != oldValue { onStateChange?(state) } }
    }

    @ObservationIgnored var onStateChange: ((AuthState) -> Void)?
    @ObservationIgnored private(set) var client: APIClient!

    private let store: TokenStore
    private let cookies: CookieSource
    private let exchanger: SessionExchanger

    init(baseURL: URL, store: TokenStore, cookies: CookieSource, build: String, session: URLSession = .shared) {
        self.store = store
        self.cookies = cookies
        state = store.read() == nil ? .signedOut : .signedIn

        let userAgent = "Selvan-iOS/\(build)"
        exchanger = SessionExchanger(
            baseURL: baseURL, session: session, cookies: cookies, store: store, userAgent: userAgent
        )
        client = APIClient(
            baseURL: baseURL,
            session: session,
            store: store,
            exchanger: exchanger,
            userAgent: userAgent,
            events: .init(
                signedOut: { [weak self] in await self?.signOutLocally() },
                upgradeRequired: { [weak self] in await self?.requireUpdate() }
            )
        )
    }

    /// Sign-in: swap the webview cookie for a token, which switches to the tabs.
    /// Shares the exchange with any native screen already waiting on one.
    @discardableResult
    func signIn() async -> Bool {
        switch await exchanger.exchange(staleToken: nil) {
        case .token:
            if state == .signedOut { state = .signedIn }
            return true
        case .cookieRejected:
            await signOutLocally()
        case .upgradeRequired:
            requireUpdate()
        case .failed:
            break
        }
        return false
    }

    /// Ends the server session (best effort: an unreachable server must not trap
    /// the user signed in), then signs out locally.
    func signOut() async {
        await client.endSession()
        await signOutLocally()
    }

    /// Deletes the token and the webview cookies, then flips to the sign-in root.
    func signOutLocally() async {
        store.clear()
        await cookies.clear()
        if state != .updateRequired { state = .signedOut }
    }

    private func requireUpdate() {
        state = .updateRequired
    }
}
