import UIKit

/// Hands a path (`/records`) to Hotwire's navigator (ADR 0007). A native screen
/// never builds the next screen.
protocol NativeRouter {
    func route(_ path: String)
    /// Back one screen, or out of the modal it's in.
    func pop()
}

/// The global menu behind the app-drawn "⋯" on the three tab roots. Its items
/// are coded here, not sent by web pages over the bridge.
enum GlobalMenuItem: CaseIterable {
    case profile
    case forme
    case records
    case heatmap
    case gear
    case integrations
    case signOut

    var label: String {
        switch self {
        case .profile: "Profil"
        case .forme: "Forme"
        case .records: "Records"
        case .heatmap: "Heatmap"
        case .gear: "Matériel"
        case .integrations: "Intégrations"
        case .signOut: "Se déconnecter"
        }
    }

    /// `nil` for Se déconnecter, which ends the session instead of opening a page.
    var path: String? {
        switch self {
        case .profile: "/user"
        case .forme: "/forme"
        case .records: "/records"
        case .heatmap: "/heatmap"
        case .gear: "/gears"
        case .integrations: "/igpsport_connection/edit"
        case .signOut: nil
        }
    }
}

enum GlobalMenu {
    static let barButtonTag = 1003

    static func select(_ item: GlobalMenuItem, router: NativeRouter, signOut: () -> Void) {
        if let path = item.path { router.route(path) } else { signOut() }
    }

    static func barButton(router: NativeRouter, signOut: @escaping () -> Void) -> UIBarButtonItem {
        let actions = GlobalMenuItem.allCases.map { item in
            UIAction(title: item.label, attributes: item == .signOut ? .destructive : []) { _ in
                select(item, router: router, signOut: signOut)
            }
        }
        let button = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: actions))
        button.accessibilityLabel = "Menu"
        return button
    }
}
