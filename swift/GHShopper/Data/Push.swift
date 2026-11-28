import Foundation
import SwiftUI
import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

/// Staff notifications through Firebase: new order, payment, piece request,
/// driver updates, chat… Missing setup or failures are ignored: the app
/// works the same, just without pushes.
@MainActor
final class Push: NSObject, ObservableObject {
    static let shared = Push()

    /// Kinds the server sends (each can be turned off per phone).
    static let kinds: [(key: String, title: String, sub: String, icon: String)] = [
        ("orders", "الطلبات الجديدة", "من الموقع والتطبيق والشركاء، وقبول العروض", "doc.text.fill"),
        ("payments", "الدفعات", "رابط الدفع، الموقع، المحفظة، M Tuner", "creditcard.fill"),
        ("requests", "طلبات القطع", "لما عميل يطلب قطعة", "sparkles"),
        ("drivers", "المناديب", "طلع للتوصيل، تم التسليم، ما قدر يسلّم، سلّم كاش", "car.fill"),
        ("customers", "العملاء", "رسائل المحادثة، التقييمات، عميل جديد سجّل", "person.2.fill"),
        ("system", "النظام", "تنبيهات الخلل، مراقبة المواقع، ملخص الصباح", "gearshape.fill"),
    ]

    @Published private(set) var token: String?
    @Published var pending: PendingRoute?
    @Published private(set) var authorized = false
    private var configured = false
    private var sentFor: String?

    /// Firebase is set up only when its plist is in the app.
    func configure() {
        guard !configured, Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        configured = true
    }

    /// After sign-in (staff only): ask permission, register the phone.
    func start() async {
        guard configured, let s = Api.shared.session, !s.isDriver else { return }
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        authorized = ok
        guard ok else { return }
        UIApplication.shared.registerForRemoteNotifications()
        if let t = try? await Messaging.messaging().token() { await register(t) }
    }

    fileprivate func register(_ t: String) async {
        token = t
        let key = "\(Api.shared.session?.token ?? ""):\(t)"
        guard sentFor != key, Api.shared.session.map({ !$0.isDriver }) == true else { return }
        do {
            try await Api.shared.post("/ps/push-device", ["token": t, "platform": "ios"])
            sentFor = key
        } catch {}
    }

    /// Opens what a notification is about.
    func open(_ info: [AnyHashable: Any]) {
        let type = info["type"] as? String
        let orderId = (info["ps_order_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        Task {
            await Store.shared.refresh()
            if type == "product_request", let id = info["request_id"] as? String,
               Store.shared.requests.contains(where: { $0.id == id }) {
                pending = PendingRoute(route: .request(id))
            } else if type == "product_request" {
                pending = PendingRoute(route: .page(.requests))
            } else if let orderId, Store.shared.order(orderId) != nil {
                pending = PendingRoute(route: .order(orderId))
            } else if let d = info["driver_id"] as? String, Store.shared.driver(d) != nil {
                pending = PendingRoute(route: .driver(d))
            } else if type == "new_order" || type == "web_payment" {
                pending = PendingRoute(route: .page(.orders))
            }
        }
    }

    // MARK: per-phone preferences

    func loadMuted() async -> Set<String> {
        guard let t = token, let enc = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
        let r = J(try? await Api.shared.get("/ps/push-prefs?token=\(enc)"))
        return Set(r["muted"].array.compactMap(\.string))
    }

    func saveMuted(_ muted: Set<String>) async throws {
        guard let t = token else { throw ApiError(message: "الإشعارات مب مفعّلة على هذا الجهاز") }
        try await Api.shared.put("/ps/push-prefs", ["token": t, "muted": Array(muted)])
    }
}

struct PendingRoute: Identifiable {
    let id = UUID()
    let route: Route
}

extension Push: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in await Push.shared.register(fcmToken) }
    }
}

extension Push: UNUserNotificationCenterDelegate {
    /// In the app: show the banner too, and refresh the data.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        Task { @MainActor in await Store.shared.refresh() }
        return [.banner, .sound, .badge, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        await MainActor.run { Push.shared.open(info) }
    }
}

/// Hands the APNs token to Firebase.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated { Push.shared.configure() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }
}

/// Settings → notifications: which kinds this phone gets.
struct NotificationSettingsView: View {
    @ObservedObject private var push = Push.shared
    @State private var muted: Set<String> = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        Form {
            if !push.authorized && push.token == nil {
                Section {
                    Label("الإشعارات مقفلة لهذا التطبيق", systemImage: "bell.slash")
                    Button("افتح إعدادات الجهاز") { openURL(UIApplication.openSettingsURLString) }
                } footer: { Text("فعّل الإشعارات من الإعدادات عشان توصلك الطلبات الجديدة والدفعات.") }
            }
            Section {
                ForEach(Push.kinds, id: \.key) { k in
                    Toggle(isOn: Binding(get: { !muted.contains(k.key) }, set: { on in
                        if on { muted.remove(k.key) } else { muted.insert(k.key) }
                        Task { do { try await push.saveMuted(muted) } catch { self.error = error.localizedDescription } }
                    })) {
                        Label { VStack(alignment: .leading) { Text(k.title); Text(k.sub).font(.ghSmall).foregroundStyle(GH.secondary) } } icon: {
                            Image(systemName: k.icon).foregroundStyle(GH.burgundy)
                        }
                    }
                    .disabled(loading || push.token == nil)
                }
            } header: { Text("وش يوصلك على هذا الجهاز") } footer: { Text("كل جهاز يختار لحاله. التغيير ينحفظ على طول.") }
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle("الإشعارات")
        .task {
            await push.start()
            muted = await push.loadMuted()
            loading = false
        }
        .errorAlert($error)
    }
}
