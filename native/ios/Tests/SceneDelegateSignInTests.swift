import Foundation
import HotwireNative
import Testing
@testable import Selvan

@Suite("Login screen sign-in")
@MainActor
struct SceneDelegateSignInTests {
    private let base = URL(string: "https://selvan.test")!

    private func proposal(_ path: String, unauthenticated: Bool = false) -> VisitProposal {
        VisitProposal(
            url: base.appendingPathComponent(path),
            options: VisitOptions(action: .advance),
            properties: unauthenticated ? ["unauthenticated": true] : [:]
        )
    }

    private func makeDelegate(signIn: @escaping () async -> Void = {}) -> (SceneDelegate, () -> Int) {
        let delegate = SceneDelegate()
        var calls = 0
        delegate.signIn = {
            calls += 1
            await signIn()
        }
        return (delegate, { calls })
    }

    @Test("a page past the auth wall is rejected in the login screen and starts the sign-in")
    func signsInPastTheAuthWall() async {
        let (delegate, calls) = makeDelegate()

        let result = delegate.handle(proposal: proposal("/"), from: delegate.unauthenticatedNavigator)

        guard case .reject = result else { Issue.record("expected .reject, got \(result)"); return }
        await delegate.signInTask?.value
        #expect(calls() == 1)
    }

    @Test("a signed-out page navigates normally inside the login screen")
    func navigatesSignedOutPages() {
        let (delegate, calls) = makeDelegate()

        let result = delegate.handle(
            proposal: proposal("/users/new", unauthenticated: true),
            from: delegate.unauthenticatedNavigator
        )

        guard case .accept = result else { Issue.record("expected .accept, got \(result)"); return }
        #expect(calls() == 0)
        #expect(!delegate.isSigningIn)
    }

    @Test("the tab shell's navigators are left alone")
    func ignoresTabNavigators() {
        let (delegate, calls) = makeDelegate()
        let dashboard = Navigator(configuration: .init(name: "dashboard", startLocation: base))

        let result = delegate.handle(proposal: proposal("/activities"), from: dashboard)

        guard case .accept = result else { Issue.record("expected .accept, got \(result)"); return }
        #expect(calls() == 0)
    }

    @Test("a failed exchange removes the loading state and leaves the login page usable")
    func failedExchangeLeavesLoginUsable() async {
        let (delegate, _) = makeDelegate()

        _ = delegate.handle(proposal: proposal("/"), from: delegate.unauthenticatedNavigator)
        #expect(delegate.isSigningIn)

        await delegate.signInTask?.value
        #expect(!delegate.isSigningIn)
    }

    @Test("a second proposal while signing in doesn't start another exchange")
    func singleLoadingState() async {
        let (delegate, calls) = makeDelegate()

        _ = delegate.handle(proposal: proposal("/"), from: delegate.unauthenticatedNavigator)
        let second = delegate.handle(proposal: proposal("/activities"), from: delegate.unauthenticatedNavigator)

        guard case .reject = second else { Issue.record("expected .reject, got \(second)"); return }
        await delegate.signInTask?.value
        #expect(calls() == 1)
    }
}
