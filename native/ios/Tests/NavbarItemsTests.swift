import Testing
@testable import Velo

@Suite("NavbarButtonsComponent items")
struct NavbarItemsTests {
    private let menuItem = NavbarButtonsComponent.Item(title: "Profil", iosImage: "person", androidImage: nil, style: nil)
    private let primary = NavbarButtonsComponent.Item(title: "Enregistrer", iosImage: nil, androidImage: nil, style: "primary")

    @Test("a screen's own primary action is drawn")
    func primaryAction() {
        #expect(NavbarButtonsComponent.ownAction([primary]) == primary)
    }

    @Test("the web's global menu items are no longer drawn")
    func menuItemsIgnored() {
        #expect(NavbarButtonsComponent.ownAction([menuItem, menuItem]) == nil)
        #expect(NavbarButtonsComponent.ownAction([menuItem]) == nil)
        #expect(NavbarButtonsComponent.ownAction([]) == nil)
    }
}
