import Testing

@Suite("GlobalMenu")
struct GlobalMenuTests {
    private final class FakeRouter: NativeRouter {
        var routed: [String] = []
        func route(_ path: String) { routed.append(path) }
        func pop() {}
    }

    @Test("the menu lists the app's destinations in order")
    func labels() {
        #expect(GlobalMenuItem.allCases.map(\.label) == [
            "Profil", "Forme", "Records", "Heatmap", "Matériel", "Intégrations", "Se déconnecter",
        ])
    }

    @Test("each item routes its URL through the router", arguments: [
        (GlobalMenuItem.profile, "/user"),
        (.forme, "/forme"),
        (.records, "/records"),
        (.heatmap, "/heatmap"),
        (.gear, "/gears"),
        (.integrations, "/igpsport_connection/edit"),
    ])
    func routes(item: GlobalMenuItem, path: String) {
        let router = FakeRouter()
        var signOuts = 0

        GlobalMenu.select(item, router: router) { signOuts += 1 }

        #expect(router.routed == [path])
        #expect(signOuts == 0)
    }

    @Test("signing out routes nothing and signs out once")
    func signOut() {
        let router = FakeRouter()
        var signOuts = 0

        GlobalMenu.select(.signOut, router: router) { signOuts += 1 }

        #expect(router.routed.isEmpty)
        #expect(signOuts == 1)
    }
}
