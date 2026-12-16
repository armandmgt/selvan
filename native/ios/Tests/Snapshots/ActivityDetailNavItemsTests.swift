import Testing
import UIKit
@testable import Selvan

@Suite("Activity detail nav items")
@MainActor
struct ActivityDetailNavItemsTests {
    @Test("the share item shows only with a share link")
    func shareItem() {
        let items = ActivityDetailNavItems { _, _ in }
        items.update(shareURL: nil, visibility: .private, enabled: true, handlers: ActivityDetailActions())
        #expect(items.items == [items.actions])
        items.update(shareURL: URL(string: "https://selvan.example/a/t"), visibility: .shareable, enabled: true, handlers: ActivityDetailActions())
        #expect(items.items == [items.actions, items.share])
    }

    @Test("the actions menu checks the current visibility, then offers Modifier and Supprimer")
    func menu() throws {
        let menu = ActivityDetailNavItems.menu(visibility: .shareable, handlers: ActivityDetailActions())
        let visibility = try #require(menu.children.first as? UIMenu)
        #expect(visibility.title == "Visibilité")
        #expect(visibility.options.contains(.singleSelection))
        let options = visibility.children.compactMap { $0 as? UIAction }
        #expect(options.map(\UIAction.title) == ["Privée", "Partageable", "Publique"])
        #expect(options.map(\UIAction.state) == [.off, .on, .off])
        let rest = menu.children.dropFirst().compactMap { $0 as? UIAction }
        #expect(rest.map(\UIAction.title) == ["Modifier", "Supprimer"])
        #expect(rest.last?.attributes.contains(.destructive) == true)
    }

    @Test("actions are disabled until the activity loads")
    func disabled() {
        let items = ActivityDetailNavItems { _, _ in }
        items.update(shareURL: nil, visibility: .private, enabled: false, handlers: ActivityDetailActions())
        #expect(!items.actions.isEnabled)
    }
}
