import SwiftUI

/// Shipping to the other Gulf countries (same settings as the dashboard).
struct GulfShippingView: View {
    @State private var s: [String: Any]?
    @State private var meta: [[String: Any]] = []
    @State private var fee = ""
    @State private var saving = false
    @State private var error: String?
    @State private var toast: String?
    @State private var askToggle: Bool?

    private var enabled: Bool { J(s)["enabled"].bool }
    private func int(_ k: String, _ d: Int) -> Int { J(s)[k].int ?? d }
    private var countries: [String: Any] { (s?["countries"] as? [String: Any]) ?? [:] }

    var body: some View {
        Form {
            if s == nil {
                if let error { Text(error).foregroundStyle(GH.secondary) } else { ProgressView() }
            } else {
                Section {
                    Toggle(isOn: Binding(get: { enabled }, set: { askToggle = $0 })) {
                        VStack(alignment: .leading) {
                            Text("الشحن لدول الخليج")
                            Text(enabled ? "شغّال في الموقع والتطبيق" : "موقّف").font(.ghSmall).foregroundStyle(GH.secondary)
                        }
                    }
                } footer: { Text("الأسعار تطلع للعميل بعملة بلده، والدفع دايماً بالريال العماني عبر أموال.") }
                Section {
                    AmountRow(label: "سعر الشحن", text: $fee)
                    Stepper("من: \(int("min_days", 3)) أيام", value: Binding(get: { int("min_days", 3) }, set: { v in
                        s?["min_days"] = v
                        if int("max_days", 5) < v { s?["max_days"] = v }
                    }), in: 0...60)
                    Stepper("إلى: \(int("max_days", 5)) أيام", value: Binding(get: { int("max_days", 5) }, set: { v in
                        s?["max_days"] = max(v, int("min_days", 3))
                    }), in: 0...60)
                } header: { Text("السعر والمدة") } footer: { Text("المدة تنضاف على مدة تجهيز الطلب نفسه (أيام عمل).") }
                Section {
                    Picker("", selection: Binding(get: { J(s)["carrier"].string ?? "genacom" }, set: { s?["carrier"] = $0 })) {
                        Text("جيناكم").tag("genacom"); Text("DHL").tag("dhl")
                    }.pickerStyle(.segmented)
                } header: { Text("الشركة الافتراضية للطلبات الجديدة") } footer: {
                    Text("العميل يشوف «شحن سريع لباب البيت» بدون اسم الشركة. تختار جيناكم أو DHL لكل طلب من صفحة الطلب.")
                }
                Section("الدول") {
                    ForEach(meta.indices, id: \.self) { i in
                        let m = J(meta[i])
                        let code = m["code"].str
                        let c = J(countries[code])
                        Toggle(isOn: Binding(get: { c["enabled"].bool }, set: { v in
                            var all = countries
                            var row = (all[code] as? [String: Any]) ?? [:]
                            row["enabled"] = v
                            all[code] = row
                            s?["countries"] = all
                        })) {
                            VStack(alignment: .leading) {
                                Text(m["name_ar"].str)
                                Text("1 ر.ع = \(c["rate"].string ?? m["default_rate"].str) \(m["symbol"].str)").font(.ghSmall).foregroundStyle(GH.secondary)
                            }
                        }
                    }
                }
                Text("أسعار الصرف وروابط التتبّع والملاحظة للعميل تتعدّل من لوحة التحكم.").font(.ghSmall).foregroundStyle(GH.secondary).listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle("شحن الخليج")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else if s != nil { Button("حفظ") { Task { await save() } }.bold() }
            }
        }
        .overlay(alignment: .top) { ToastView(text: $toast) }
        .task { await load() }
        .confirmationDialog(askToggle == true ? "نشغّل الشحن للخليج؟" : "نوقف الشحن للخليج؟",
                            isPresented: Binding(get: { askToggle != nil }, set: { if !$0 { askToggle = nil } }), titleVisibility: .visible) {
            Button(askToggle == true ? "شغّل" : "وقّف", role: askToggle == true ? nil : .destructive) {
                if let on = askToggle { Task { await toggle(on) } }
            }
        } message: {
            Text(askToggle == true ? "العملاء في السعودية والإمارات والكويت وقطر والبحرين يقدرون يطلبون من الموقع والتطبيق." : "الطلبات الحالية ما تتأثر.")
        }
        .errorAlert(Binding(get: { s == nil ? nil : error }, set: { error = $0 }))
    }

    private func load() async {
        do {
            let r = J(try await Api.shared.get("/admin/gcc-shipping"))
            s = r["data"].dict
            meta = r["countries"].array.compactMap(\.dict)
            fee = r["data"]["fee"].string ?? "5"
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        guard var body = s else { return }
        saving = true
        defer { saving = false }
        body["fee"] = Fmt.parseAmount(fee) ?? body["fee"]
        do {
            s = J(try await Api.shared.put("/admin/gcc-shipping", body.mapValues { Optional($0) }))["data"].dict ?? s
            toast = "تم الحفظ، ويطلع للعملاء على طول"
        } catch { self.error = error.localizedDescription }
    }

    private func toggle(_ on: Bool) async {
        saving = true
        defer { saving = false }
        do {
            // only the switch: unsaved edits on the page stay unsaved
            var cur = J(try await Api.shared.get("/admin/gcc-shipping"))["data"].dict ?? [:]
            cur["enabled"] = on
            try await Api.shared.put("/admin/gcc-shipping", cur.mapValues { Optional($0) })
            s?["enabled"] = on
            toast = on ? "الشحن للخليج شغّال" : "الشحن للخليج موقّف"
        } catch { self.error = error.localizedDescription }
    }
}
