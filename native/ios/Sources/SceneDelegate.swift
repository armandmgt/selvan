import HotwireNative
import SwiftUI
import UIKit

/// The window root follows `AuthSession.state`: the tabs when signed in, the
/// unauthenticated navigator (start location `/session/new`) when signed out,
/// the update screen on a 426. A stored token opens straight on the tabs.
/// Without one, the login screen rejects the first proposal to a page the path
/// configuration doesn't mark `unauthenticated` (the redirect after a
/// successful sign-in) and exchanges the webview cookie for a token instead,
/// which signs in. Authenticated pages that load without a proposal (a
/// still-valid cookie redirecting `/session/new` server-side, so cookie-only
/// installs migrate silently) sign in through the `bridge--authentication`
/// connect message (`AuthenticationComponent`). On logout, the path
/// configuration marks `/session/new` with `is_after_sign_out_path: true`;
/// intercepting that proposal signs out locally.
class SceneDelegate: UIResponder, UIWindowSceneDelegate, NavigatorDelegate {
    var window: UIWindow?

    var signIn: () async -> Void = { _ = await AuthSession.shared.signIn() }
    private(set) var signInTask: Task<Void, Never>?
    private var signingInView: UIView?
    var isSigningIn: Bool { signingInView != nil }

    private(set) lazy var unauthenticatedNavigator = Navigator(
        configuration: .init(
            name: "unauthenticated",
            startLocation: AppConfig.baseURL.appendingPathComponent("session/new")
        ),
        delegate: self
    )

    private var tabs: AppTabsController?
    private var badge: NotificationBadge?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        let auth = AuthSession.shared
        auth.onStateChange = { [weak self] in self?.show($0) }
        show(auth.state)
        window?.makeKeyAndVisible()
    }

    // MARK: NavigatorDelegate

    func handle(proposal: VisitProposal, from navigator: Navigator) -> ProposalResult {
        // File exports (e.g. GPX) are served as attachments WKWebView can't
        // render. Download them natively — reusing the webview's session
        // cookies — and offer a share sheet instead of pushing a doomed visit.
        if proposal.url.pathExtension == "gpx" {
            FileDownloader.download(from: proposal.url, presentingFrom: navigator)
            return .reject
        }

        // The sign-out path-property only signals an *authenticated* webview
        // bouncing back to the login screen. The unauthenticated navigator's
        // own initial route to /session/new also carries this property —
        // accepting it there is required, otherwise nothing renders.
        let isSignOut = proposal.properties["is_after_sign_out_path"] as? Bool == true
        let fromTabBar = navigator !== unauthenticatedNavigator
        if isSignOut && fromTabBar {
            Task { await AuthSession.shared.signOutLocally() }
            return .reject
        }

        if !fromTabBar, proposal.properties["unauthenticated"] as? Bool != true {
            signInPastLogin()
            return .reject
        }

        // Cross-tab routing. Each bottom tab owns a section of the app, but by
        // default a tapped link pushes onto whatever tab's stack it came from —
        // so an activity opened from the dashboard feed would land in the
        // dashboard stack, duplicating what the Activités tab owns. The server's
        // path-configuration tags each section with the tab that owns it; when a
        // proposal names a *different* tab than the one showing, switch to it and
        // route there, then reject so the originating navigator doesn't also
        // push it. Modals present over the current tab, so they're left alone.
        if fromTabBar,
           proposal.properties["context"] as? String != "modal",
           let tabs,
           let tab = (proposal.properties["tab"] as? String).flatMap(AppTab.init(rawValue:)),
           tab != tabs.model.selection {
            tabs.route(proposal.url, inTab: tab)
            return .reject
        }

        // The planner presents full screen over the tabs, not inside the
        // navigator's modal stack.
        if fromTabBar, let tabs,
           proposal.properties["view_controller"] as? String == PlannerViewController.pathConfigurationIdentifier,
           let destination = PlannerRoute.destination(for: proposal.url) {
            let planner = PlannerViewController(
                destination: destination,
                api: AuthSession.shared.client,
                router: NavigatorRouter(navigator: navigator)
            )
            tabs.present(planner, animated: true)
            return .reject
        }

        #if DEBUG
        if fromTabBar, let badge, NativeDashboardSwitch.opens(
            proposal.url,
            enabled: UserDefaults.standard.bool(forKey: NativeDashboardSwitch.defaultsKey)
        ) {
            return .acceptCustom(DashboardViewController(
                api: AuthSession.shared.client,
                router: NavigatorRouter(navigator: navigator),
                badge: badge
            ))
        }
        #endif

        if fromTabBar, let screen = nativeScreen(for: proposal, in: navigator) {
            return .acceptCustom(screen)
        }

        return .accept
    }

    /// The native screen the path configuration routes `proposal` to (ADR 0007).
    private func nativeScreen(for proposal: VisitProposal, in navigator: Navigator) -> UIViewController? {
        switch proposal.properties["view_controller"] as? String {
        case ActivitiesListViewController.pathConfigurationIdentifier:
            guard let badge else { return nil }
            return ActivitiesListViewController(
                api: AuthSession.shared.client,
                router: NavigatorRouter(navigator: navigator),
                badge: badge
            )
        case ActivityDetailViewController.pathConfigurationIdentifier:
            guard let id = ActivityDetailRoute.activityID(for: proposal.url) else { return nil }
            let tab = (proposal.properties["tab"] as? String).flatMap(AppTab.init(rawValue:))
            return ActivityDetailViewController(
                activityID: id,
                api: AuthSession.shared.client,
                router: NavigatorRouter(navigator: navigator, root: tab?.url)
            )
        default:
            return nil
        }
    }

    /// The review modal is terminal by design, which would trap a rider whose
    /// page can't load — and a ride ends where signal is worst. On a failed visit,
    /// hand back the Fermer we otherwise withhold.
    func visitableDidFailRequest(_ visitable: Visitable, error: HotwireNativeError, retryHandler: RetryBlock?) {
        let viewController = visitable.visitableViewController
        if let modal = viewController.navigationController,
           modal.isModalInPresentation,
           visitable.initialVisitableURL.path == "/activities/new" {
            modal.isModalInPresentation = false
            viewController.navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "Fermer",
                primaryAction: UIAction { [weak modal] _ in
                    modal?.presentingViewController?.dismiss(animated: true)
                }
            )
        }

        if let errorPresenter = visitable as? ErrorPresenter {
            errorPresenter.presentError(error, retryHandler: retryHandler)
        }
    }

    // MARK: Auth transitions

    /// Covers the login page while the cookie is exchanged. On success the
    /// root has already switched to the tabs; on failure the login page is
    /// usable again (a 426 shows the update screen instead).
    private func signInPastLogin() {
        guard signingInView == nil else { return }
        let root = unauthenticatedNavigator.rootViewController.view!
        let overlay = UIView(frame: root.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = .systemBackground
        overlay.accessibilityIdentifier = "signing-in"
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        overlay.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])
        root.addSubview(overlay)
        signingInView = overlay

        signInTask = Task { @MainActor [weak self] in
            await self?.signIn()
            overlay.removeFromSuperview()
            self?.signingInView = nil
        }
    }

    private func show(_ state: AuthState) {
        switch state {
        case .signedIn:
            guard !(window?.rootViewController is AppTabsController) else { return }
            let model = AppTabsModel()
            // Before the tabs: creating them already proposes the first tab's root.
            badge = NotificationBadge(api: AuthSession.shared.client, tabs: model)
            let tabs = AppTabsController(model: model, navigatorDelegate: self)
            self.tabs = tabs
            window?.rootViewController = tabs
        case .signedOut:
            tabs = nil
            badge = nil
            window?.rootViewController = unauthenticatedNavigator.rootViewController
            if unauthenticatedNavigator.rootViewController.viewControllers.isEmpty {
                unauthenticatedNavigator.start()
            } else {
                unauthenticatedNavigator.rootViewController.popToRootViewController(animated: false)
                unauthenticatedNavigator.reload()
            }
        case .updateRequired:
            tabs = nil
            badge = nil
            window?.rootViewController = UIHostingController(rootView: UpdateRequiredView())
        }
    }
}
