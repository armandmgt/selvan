import SwiftUI
import UIKit

/// What a native tab root's screen model is told about its lifecycle.
@MainActor
protocol TabRootModel: AnyObject {
    /// The screen is showing again: first show, back, modal dismiss, tab switch.
    func appeared()
    func disappeared()
    func enteredForeground()
    func tabReselected()
}

extension ActivitiesListModel: TabRootModel {}
extension DashboardModel: TabRootModel {}

/// A native screen at the root of a tab: turns UIKit's and the tab bar's events
/// into the screen model's refetch triggers.
class TabRootViewController<Content: View>: UIHostingController<Content> {
    private let appTab: AppTab
    private let model: TabRootModel

    init(tab: AppTab, model: TabRootModel, rootView: Content) {
        appTab = tab
        self.model = model
        super.init(rootView: rootView)
        title = tab.title

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(enteredForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(modalDismissed), name: .modalStackDidDismiss, object: nil)
        center.addObserver(self, selector: #selector(tabSelected), name: .appTabSelected, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Covers the first show and the way back from a pushed screen.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model.appeared()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.disappeared()
    }

    /// On top of its tab's stack, with nothing presented over it.
    private var isFrontmost: Bool {
        navigationController?.topViewController === self && navigationController?.presentedViewController == nil
    }

    @objc private func enteredForeground() {
        model.enteredForeground()
    }

    /// Sheets don't send their presenter appearance callbacks.
    @objc private func modalDismissed() {
        if isFrontmost, viewIfLoaded?.window != nil { model.appeared() }
    }

    /// A tab switch doesn't reliably send appearance callbacks either.
    @objc private func tabSelected(_ notification: Notification) {
        guard let selection = notification.object as? AppTabSelection else { return }
        guard selection.tab == appTab else { return model.disappeared() }
        guard isFrontmost else { return }
        switch selection.change {
        case .switched: model.appeared()
        case .reselected: model.tabReselected()
        }
    }
}
