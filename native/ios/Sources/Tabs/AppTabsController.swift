import HotwireNative
import SwiftUI
import UIKit

/// The authenticated root: a SwiftUI `TabView` the app owns, each tab hosting a
/// Hotwire `Navigator`, so a tab can later become a native screen. Rebuilt on
/// every sign-in, which gives fresh navigators.
final class AppTabsController: UIHostingController<AppTabsView>, UINavigationControllerDelegate {
    let model: AppTabsModel
    private let navigators: [AppTab: Navigator]

    init(navigatorDelegate: NavigatorDelegate) {
        let model = AppTabsModel()
        self.model = model
        navigators = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { tab in
            (tab, Navigator(configuration: .init(name: tab.rawValue, startLocation: tab.url), delegate: navigatorDelegate))
        })

        weak var weakSelf: AppTabsController?
        let navigators = navigators
        super.init(rootView: AppTabsView(
            model: model,
            navigators: navigators,
            onSelect: { weakSelf?.select($0) },
            onFab: { weakSelf?.handleFab() }
        ))
        weakSelf = self

        for navigator in navigators.values {
            navigator.rootViewController.delegate = self
        }
        syncRecordingState()
        for name in [Notification.Name.recordingStateDidChange, .unsentRecordingsDidChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(syncRecordingState), name: name, object: nil
            )
        }
        startedNavigator(for: model.selection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var activeNavigator: Navigator { startedNavigator(for: model.selection) }

    /// A tab's navigator, started the first time the tab shows.
    @discardableResult
    private func startedNavigator(for tab: AppTab) -> Navigator {
        let navigator = navigators[tab]!
        if navigator.rootViewController.viewControllers.isEmpty {
            navigator.start()
        }
        return navigator
    }

    func select(_ tab: AppTab) {
        let change = model.select(tab)
        switch change {
        case .switched: startedNavigator(for: tab)
        case .reselected: navigators[tab]!.rootViewController.popToRootViewController(animated: true)
        }
        NotificationCenter.default.post(name: .appTabSelected, object: AppTabSelection(tab: tab, change: change))
    }

    /// Into a tab never shown yet, `url` becomes the tab's root: starting the
    /// navigator first would race its root visit against this one and leave the
    /// tab on a spinner.
    func route(_ url: URL, inTab tab: AppTab) {
        model.select(tab)
        navigators[tab]!.route(url)
    }

    /// `isModalInPresentation` makes the review terminal: after Arrêter the only
    /// ways out are Enregistrer and Supprimer. `RecordingReviewComponent` clears
    /// the flag when it dismisses, since the modal navigator is shared with the
    /// FAB's own modals.
    func presentRecordingReview() {
        let navigator = activeNavigator
        navigator.route(AppConfig.baseURL.appendingPathComponent("activities/new"))
        navigator.modalRootViewController.isModalInPresentation = true
    }

    /// The "⋯" goes on each tab's root only. Modals live in the navigator's
    /// separate modal stack, which never gets this delegate.
    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        let item = viewController.navigationItem
        guard viewController === navigationController.viewControllers.first,
              item.rightBarButtonItems?.contains(where: { $0.tag == GlobalMenu.barButtonTag }) != true else { return }

        let button = GlobalMenu.barButton(router: self) {
            Task { await AuthSession.shared.signOut() }
        }
        item.setBridgeRightBarButton(button, tag: GlobalMenu.barButtonTag)
    }

    @objc private func syncRecordingState() {
        model.isRecording = RecordingController.shared.isActive
        model.unsentCount = RecordingController.shared.unsentRecordingCount
    }

    /// `/activities/new` and `/planned_routes/new` end in `/new`, so the path
    /// configuration presents them modally.
    private func handleFab() {
        switch model.fabMode {
        case .record, .recording:
            presentRecording()
        case .newActivity:
            // The plain upload form, never the review of a recording parked by an
            // earlier Arrêter whose page failed to load.
            RecordingController.shared.pendingHandoff = nil
            activeNavigator.route(AppConfig.baseURL.appendingPathComponent("activities/new"))
        case .newRoute:
            activeNavigator.route(AppConfig.baseURL.appendingPathComponent("planned_routes/new"))
        }
    }

    /// Full screen with `isModalInPresentation`: no swipe-to-dismiss, so a
    /// recording closes only through its Fermer/Arrêter buttons.
    private func presentRecording() {
        let navigationController = UINavigationController(rootViewController: RecordingViewController())
        navigationController.modalPresentationStyle = .fullScreen
        navigationController.isModalInPresentation = true
        present(navigationController, animated: true)
    }
}

extension AppTabsController: NativeRouter {
    func route(_ path: String) {
        activeNavigator.route(AppConfig.baseURL.appending(path: path))
    }

    func pop() {
        activeNavigator.pop()
    }
}

/// Routes into the navigator a native screen lives in.
struct NavigatorRouter: NativeRouter {
    weak var navigator: Navigator?
    /// Where `pop()` goes from a stack's only screen. Cross-tab routing into a
    /// tab never shown makes the routed screen that tab's root, with nothing
    /// under it to pop back to.
    var root: URL?

    func route(_ path: String) {
        navigator?.route(AppConfig.baseURL.appending(path: path))
    }

    func pop() {
        guard let navigator else { return }
        if let root,
           navigator.activeNavigationController === navigator.rootViewController,
           navigator.rootViewController.viewControllers.count == 1 {
            navigator.route(root, options: VisitOptions(action: .replace))
        } else {
            navigator.pop()
        }
    }
}

extension Notification.Name {
    /// Posted when a navigator's modal stack is dismissed, by a swipe or by
    /// Hotwire. Sheets don't send their presenter appearance callbacks, so
    /// native screens underneath listen for this instead.
    static let modalStackDidDismiss = Notification.Name("ModalStackDidDismiss")
}

/// Every navigator's main and modal stack (`Hotwire.config.defaultNavigationController`).
final class SelvanNavigationController: HotwireNavigationController {
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            NotificationCenter.default.post(name: .modalStackDidDismiss, object: self)
        }
    }
}

struct AppTabsView: View {
    let model: AppTabsModel
    let navigators: [AppTab: Navigator]
    let onSelect: (AppTab) -> Void
    let onFab: () -> Void

    var body: some View {
        // TabView pops to the root on reselect only for a NavigationStack; the
        // binding's setter sees every tap, reselects included, so `onSelect` does it.
        TabView(selection: Binding(get: { model.selection }, set: onSelect)) {
            ForEach(AppTab.allCases) { tab in
                NavigatorView(navigator: navigators[tab]!)
                    .ignoresSafeArea()
                    .overlay(alignment: .bottomTrailing) {
                        RecordFab(mode: model.fabMode, unsentBadge: model.unsentBadge, action: onFab)
                            .padding(.trailing, 16)
                            .padding(.bottom, 12)
                    }
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .badge(model.badge(for: tab))
                    .tag(tab)
            }
        }
        .tint(Color.accentColor)
    }
}

private struct NavigatorView: UIViewControllerRepresentable {
    let navigator: Navigator

    func makeUIViewController(context: Context) -> UINavigationController { navigator.rootViewController }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

private struct RecordFab: View {
    let mode: FabMode
    let unsentBadge: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: mode.systemImage)
                .font(.system(size: 22))
                .frame(width: 56, height: 56)
                // Pulsing the whole glass button makes it drop taps (they fall
                // through to the web view), so only the glyph pulses.
                .modifier(Pulse(active: mode == .recording))
        }
        .modifier(FabStyle(color: mode == .recording ? .red : .accentColor))
        .accessibilityLabel(mode.accessibilityLabel)
        .overlay(alignment: .topTrailing) {
            if let unsentBadge {
                Text("\(unsentBadge)")
                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(.red))
                    .offset(x: 4, y: -4)
                    .accessibilityLabel(RecordingFormatters.unsentCount(unsentBadge))
                    .accessibilityIdentifier("unsentBadge")
            }
        }
    }
}

private struct FabStyle: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(color)
        } else {
            content.buttonStyle(.borderedProminent).buttonBorderShape(.circle).tint(color)
        }
    }
}

private struct Pulse: ViewModifier {
    let active: Bool
    @State private var dimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(active && dimmed ? 0.4 : 1)
            .animation(active ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .default, value: dimmed)
            .onAppear { dimmed = active }
            .onChange(of: active) { dimmed = active }
    }
}
