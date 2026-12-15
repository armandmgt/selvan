import UIKit

/// The detail's share and "⋯" bar items. Plain `UIBarButtonItem`s so the bar
/// groups them in one glass pill at the system size.
@MainActor
final class ActivityDetailNavItems {
    let share: UIBarButtonItem
    let actions: UIBarButtonItem
    private(set) var shareURL: URL?

    init(onShare: @escaping (URL, UIBarButtonItem) -> Void) {
        share = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"))
        share.accessibilityIdentifier = "activity_detail_share"
        actions = UIBarButtonItem(image: UIImage(systemName: "ellipsis"))
        actions.accessibilityLabel = "Actions"
        actions.accessibilityIdentifier = "activity_detail_actions"
        share.primaryAction = UIAction(image: share.image) { [weak self] _ in
            guard let self, let url = shareURL else { return }
            onShare(url, share)
        }
        share.accessibilityLabel = "Partager"
    }

    /// Right to left, as `rightBarButtonItems` expects.
    var items: [UIBarButtonItem] { shareURL == nil ? [actions] : [actions, share] }

    func update(shareURL: URL?, visibility: ActivityVisibility, enabled: Bool, handlers: ActivityDetailActions) {
        self.shareURL = shareURL
        actions.isEnabled = enabled
        actions.menu = Self.menu(visibility: visibility, handlers: handlers)
    }

    static func menu(visibility: ActivityVisibility, handlers: ActivityDetailActions) -> UIMenu {
        let visibilities = ActivityVisibility.allCases.map { option in
            UIAction(title: option.label, state: option == visibility ? .on : .off) { _ in
                if option != visibility { handlers.onVisibility(option) }
            }
        }
        return UIMenu(children: [
            UIMenu(title: "Visibilité", subtitle: visibility.label, image: UIImage(systemName: "eye"),
                   options: .singleSelection, children: visibilities),
            UIAction(title: "Modifier", image: UIImage(systemName: "pencil")) { _ in handlers.onEdit() },
            UIAction(title: "Supprimer", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                handlers.onDelete()
            },
        ])
    }
}
