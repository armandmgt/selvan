import HotwireNative
import UIKit

/// Draws a screen's own action (a single item whose `style == "primary"`) as a
/// filled bar button. Tapping replies the item index so the web controller
/// clicks the matching link/form. The global menu is not drawn here: it is the
/// app's "⋯" on the tab roots (`GlobalMenu`).
final class NavbarButtonsComponent: BridgeComponent {
    override class var name: String { "navbar-buttons" }

    static let barButtonTag = 1001

    private var viewController: UIViewController? {
        delegate?.destination as? UIViewController
    }

    override func onReceive(message: Message) {
        guard let event = Event(rawValue: message.event) else { return }
        switch event {
        case .connect: handleConnect(message: message)
        case .disconnect: removeButton()
        }
    }

    private func handleConnect(message: Message) {
        guard let data: MessageData = message.data(), let viewController else { return }

        let button = Self.ownAction(data.items).map(makePrimaryButton)
        viewController.navigationItem.setBridgeRightBarButton(button, tag: Self.barButtonTag)
    }

    /// The one action a screen sends for itself. Menu-style item lists (the web
    /// navbar's global menu) are ignored: the "⋯" on the tab roots replaces them.
    nonisolated static func ownAction(_ items: [Item]) -> Item? {
        guard items.count == 1, let only = items.first, only.style == "primary" else { return nil }
        return only
    }

    private func makePrimaryButton(_ item: Item) -> UIBarButtonItem {
        let action = UIAction(title: item.title) { [weak self] _ in
            self?.reply(to: Event.connect.rawValue, with: SelectionData(index: 0))
        }
        let button = UIBarButtonItem(primaryAction: action)
        button.style = .done
        return button
    }

    private func removeButton() {
        viewController?.navigationItem.setBridgeRightBarButton(nil, tag: Self.barButtonTag)
    }
}

// MARK: Events

private extension NavbarButtonsComponent {
    enum Event: String {
        case connect
        case disconnect
    }
}

// MARK: Message data

extension NavbarButtonsComponent {
    fileprivate struct MessageData: Decodable {
        let items: [Item]
    }

    struct Item: Decodable, Equatable {
        let title: String
        let iosImage: String?
        let androidImage: String?
        let style: String?
    }

    fileprivate struct SelectionData: Encodable {
        let index: Int
    }
}
