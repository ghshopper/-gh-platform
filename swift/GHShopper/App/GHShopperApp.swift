import SwiftUI

@main
struct GHShopperApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var api = Api.shared
    @StateObject private var store = Store.shared

    init() {
        Appearance.apply()
        Api.shared.restore()
    }

    var body: some Scene {
        WindowGroup {
            AuthGate()
                .environmentObject(api)
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
                .font(.ghBody)
                .tint(GH.burgundy)
        }
    }
}

struct AuthGate: View {
    @EnvironmentObject var api: Api
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            if !api.restored {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(GH.bg)
            } else if let s = api.session {
                LockGate {
                    if s.isDriver { DriverHomeView(name: s.name) } else { RootView() }
                }
                .id(s.token)
            } else {
                LoginView().onAppear { if store.ready { store.clear() } }
            }
        }
    }
}
