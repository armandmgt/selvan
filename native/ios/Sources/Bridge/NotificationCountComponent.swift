import HotwireNative
import UIKit

/// Mirrors the web "sorties à nommer" bell count onto the Tableau de bord tab's
/// badge. It draws nothing in the nav bar.
final class NotificationCountComponent: BridgeComponent {
    override class var name: String { "notification-count" }

    override func onReceive(message: Message) {
        guard message.event == "connect", let data: MessageData = message.data() else { return }
        let viewController = delegate?.destination as? UIViewController
        let tabs = viewController?.view.window?.rootViewController as? AppTabsController
        tabs?.model.notificationCount = data.count
    }
}

// MARK: Message data

private extension NotificationCountComponent {
    struct MessageData: Decodable {
        let count: Int
    }
}
