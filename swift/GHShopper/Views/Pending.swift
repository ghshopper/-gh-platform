import SwiftUI

// Screens still being moved from the Flutter app. Each is replaced by its
// real version as it is ported.

struct PendingView: View {
    let title: String
    var body: some View {
        EmptyState(icon: "hammer", title: title, message: "هذي الصفحة قيد النقل للنسخة الجديدة.")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ghPage()
            .navigationTitle(title)
    }
}

struct DriverHomeView: View {
    let name: String
    @EnvironmentObject var api: Api
    var body: some View {
        NavigationStack { PendingView(title: "مرحبا \(name)").toolbar { Button("خروج") { api.logout() } } }
    }
}


struct StoryProduct: Hashable {
    var raw: [String: Any]
    init(_ p: AdminProduct) { raw = p.raw }
    static func == (a: StoryProduct, b: StoryProduct) -> Bool { J(a.raw)["id"].int == J(b.raw)["id"].int }
    func hash(into h: inout Hasher) { h.combine(J(raw)["id"].int) }
}
struct StoryPickView: View { var body: some View { NavigationStack { PendingView(title: "ستوري") } } }
struct StoryComposeView: View { let products: [StoryProduct]; var body: some View { NavigationStack { PendingView(title: "ستوري") } } }
