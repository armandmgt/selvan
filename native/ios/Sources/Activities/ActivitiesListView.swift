import HotwireNative
import SwiftUI
import UIKit

/// The native Activités tab root. Reached only where the path configuration
/// gives `/activities` this `view_controller`: Debug builds launched with
/// `-nativeActivities YES` until the route goes live (#65).
final class ActivitiesListViewController: UIHostingController<ActivitiesListView>, PathConfigurationIdentifiable {
    static let pathConfigurationIdentifier = "activities_list"

    private let model: ActivitiesListModel

    init(api: ActivitiesFetching, router: NativeRouter) {
        let model = ActivitiesListModel(api: api, router: router)
        self.model = model
        super.init(rootView: ActivitiesListView(model: model))
        title = "Activités"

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
        guard selection.tab == .activities else { return model.disappeared() }
        guard isFrontmost else { return }
        switch selection.change {
        case .switched: model.appeared()
        case .reselected: model.tabReselected()
        }
    }
}

/// Wires the stateless `ActivitiesListContent` to its `ActivitiesListModel`.
struct ActivitiesListView: View {
    let model: ActivitiesListModel

    var body: some View {
        ActivitiesListContent(
            phase: model.phase,
            items: model.items,
            loadingMore: model.loadingMore,
            scrollToTopRequests: model.scrollToTopRequests,
            onRefresh: { await model.pulledToRefresh() },
            onRetry: model.retry,
            onLoadMore: model.loadMore,
            onRowTap: model.rowTapped
        )
    }
}

struct ActivitiesListContent: View {
    /// How close to the end of the loaded rows the next page starts loading.
    private static let prefetchDistance = 5

    let phase: ActivitiesListModel.Phase
    let items: [ActivitySummary]
    var loadingMore = false
    var scrollToTopRequests = 0
    var timeZone: TimeZone = .current
    var onRefresh: () async -> Void = {}
    var onRetry: () -> Void = {}
    var onLoadMore: () -> Void = {}
    var onRowTap: (ActivitySummary) -> Void = { _ in }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("activities_loading")
            case .empty:
                message("Aucune activité pour le moment.")
                    .accessibilityIdentifier("activities_empty")
            case .error:
                message("Impossible de charger les activités.", action: ("Réessayer", onRetry))
                    .accessibilityIdentifier("activities_error")
            case .content:
                list
            }
        }
        .background(Color(.systemBackground))
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, activity in
                    Button { onRowTap(activity) } label: { ActivityRow(activity: activity, timeZone: timeZone) }
                        .buttonStyle(.plain)
                        .id(activity.id)
                        .onAppear {
                            if index >= items.count - Self.prefetchDistance { onLoadMore() }
                        }
                }
                if loadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("activities_list")
            .refreshable { await onRefresh() }
            .onChange(of: scrollToTopRequests) {
                if let first = items.first { withAnimation { proxy.scrollTo(first.id, anchor: .top) } }
            }
        }
    }

    private func message(_ text: String, action: (String, () -> Void)? = nil) -> some View {
        // A scroll view, so pull-to-refresh works on the empty and error states too.
        ScrollView {
            VStack(spacing: 16) {
                Text(text)
                    .multilineTextAlignment(.center)
                if let action {
                    Button(action.0, action: action.1)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(32)
            .containerRelativeFrame([.horizontal, .vertical])
        }
        .refreshable { await onRefresh() }
    }
}
