import SwiftUI
import UIKit
import UserNotifications

/// Which kinds of staff notifications this phone or iPad gets. Each device
/// chooses on its own; the server skips the kinds a device turned off.
@MainActor
struct NotificationSettingsPage: View {
    static let kinds: [(key: String, title: String, sub: String, icon: String, color: Color)] = [
        ("orders", "الطلبات الجديدة", "من الموقع والتطبيق والشركاء، وقبول العروض", "doc.text.fill", GH.burgundy),
        ("payments", "الدفعات", "رابط الدفع، الدفع من الموقع، المحفظة، العقود", "creditcard.fill", GH.green),
        ("requests", "طلبات القطع", "لما عميل يطلب قطعة", "sparkles", GH.blue),
        ("drivers", "المناديب", "طلع للتوصيل، تم التسليم، ما قدر يسلّم، سلّم كاش", "car.fill", GH.amber),
        ("customers", "العملاء", "المحادثات، التقييمات، عميل جديد سجّل", "person.2.fill", GH.purple),
        ("system", "النظام", "تنبيهات الخلل، مراقبة المواقع، ملخص الصباح", "gearshape.fill", GH.secondary),
    ]

    @ObservedObject private var push = Push.shared
    @State private var muted: Set<String> = []
    @State private var loading = true
    @State private var allowed = true

    var body: some View {
        GHPage("الإشعارات") {
            if !allowed {
                GHSection(footer: "فعّل الإشعارات من إعدادات الجهاز عشان توصلك الطلبات الجديدة والدفعات.") {
                    Tile("الإشعارات مقفلة لهذا التطبيق", subtitle: "افتح إعدادات الجهاز",
                         action: { openURL(UIApplication.openSettingsURLString) },
                         leading: { IconBox("bell.slash.fill", color: GH.red) })
                }
            }
            GHSection("وش يوصلك على هذا الجهاز", footer: "كل جهاز يختار لحاله (الآيفون غير الآيباد). التغيير ينحفظ على طول.") {
                ForEach(Self.kinds, id: \.key) { k in
                    Tile(k.title, subtitle: k.sub, chevron: false,
                         leading: { IconBox(k.icon, color: k.color) },
                         trailing: {
                             Toggle("", isOn: binding(k.key)).labelsHidden().tint(GH.burgundy)
                                 .disabled(loading || push.token == nil)
                         })
                }
            }
        }
        .task { await load() }
    }

    private func binding(_ key: String) -> Binding<Bool> {
        Binding(get: { !muted.contains(key) }, set: { on in
            if on { muted.remove(key) } else { muted.insert(key) }
            Task { await save() }
        })
    }

    private func load() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        allowed = s.authorizationStatus != .denied
        await push.start()
        if let t = push.token, let enc = t.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
           let r = try? await Api.shared.get("/ps/push-prefs?token=\(enc)") as? JSON {
            muted = Set((r["muted"] as? [Any] ?? []).compactMap { js($0) })
        }
        loading = false
    }

    private func save() async {
        guard let t = push.token else { return }
        do {
            try await Api.shared.put("/ps/push-prefs", ["token": t, "muted": Array(muted)])
        } catch { toastError(error) }
    }
}
