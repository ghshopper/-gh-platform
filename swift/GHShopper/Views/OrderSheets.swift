import SwiftUI

// MARK: - WhatsApp message

struct MessageView: View {
    let order: Order
    let template: MsgTemplate
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $text)
                    .font(Font_.plex(16))
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(GH.card, in: RoundedRectangle(cornerRadius: 16))
                Text("تقدر تعدّل الرسالة قبل الإرسال.").font(.ghSmall).foregroundStyle(GH.secondary)
                HStack(spacing: 10) {
                    Button { UIPasteboard.general.string = text; toast = "تم النسخ" } label: {
                        Label("نسخ", systemImage: "doc.on.doc").font(.ghHeadline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(GH.card, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                    PrimaryButton(title: "إرسال واتساب", icon: "paperplane.fill") { send() }.layoutPriority(1)
                }
            }
            .padding(16)
            .background(GH.bg)
            .navigationTitle(template.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
            .overlay(alignment: .top) { ToastView(text: $toast) }
        }
        .onAppear { if text.isEmpty { text = template.build(order, store.customer(order.customerId)) } }
    }

    private func send() {
        let phone = Fmt.waPhone(store.customer(order.customerId)?.phone)
        let enc = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let s = phone == nil ? "https://wa.me/?text=\(enc)" : "https://wa.me/\(phone!)?text=\(enc)"
        guard let u = URL(string: s) else { return }
        UIApplication.shared.open(u) { ok in
            if ok { dismiss() } else { UIPasteboard.general.string = text; toast = "ما قدرت أفتح واتساب، نسخت الرسالة" }
        }
    }
}

// MARK: - Delivery

struct DeliveryView: View {
    let order: Order
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var driverId: String?
    @State private var address = ""
    @State private var note = ""
    @State private var collect = false
    @State private var method: DeliveryMethod = .home
    @State private var fee = ""
    @State private var tracking = ""
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false
    @State private var viewPhoto = false

    private static func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : "\(v)" }

    var body: some View {
        let o = order
        let s = o.driverId == driverId ? o.driverStatus : nil
        FormSheet(title: "التوصيل", saving: saving, onSave: save) {
            Section { Text("\(store.customerName(o)) · \(o.invoiceNo)").font(.ghSub).foregroundStyle(GH.secondary) }
            Section("طريقة التوصيل") {
                DeliveryPicker(value: $method)
                AmountRow(label: "رسوم التوصيل", text: $fee)
                if method.isCourier {
                    TextField("الصق رسالة \(method.carrier.label) أو الرابط", text: $tracking)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .onChange(of: method) { old, m in
                if !(old.isGulf && m.isGulf) { fee = Self.plain(store.settings.fee(for: m)) }
                if m.isCourier { driverId = nil }
            }
            if !method.isCourier {
                Section {
                    Picker("المندوب", selection: $driverId) {
                        Text("بدون مندوب").tag(String?.none)
                        ForEach(store.drivers.filter(\.active)) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    if let s { LabeledContent("الحالة") { Badge(s.label, color: s.color) } }
                }
            }
            Section {
                TextField("الحي، السكة، رقم المنزل، أو رابط الموقع", text: $address, axis: .vertical).lineLimit(2...5)
            } header: { Text("العنوان") } footer: { Text("يطلع للمندوب. تقدر تلصق رابط الموقع من خرائط قوقل.") }
            if !method.isCourier {
                Section("الدفع") {
                    Picker("", selection: $collect) { Text("مدفوعة مسبقاً").tag(false); Text("يحصّلها المندوب").tag(true) }.pickerStyle(.segmented)
                }
                Section("ملاحظة للمندوب") {
                    TextField("مثلاً: اتصل قبل لا توصل، بعد الساعة ٥", text: $note, axis: .vertical).lineLimit(2...5)
                }
            }
            if let p = o.deliveryPhotoPath {
                Section("صورة التسليم") {
                    Button { viewPhoto = true } label: {
                        Tile("صورة من المندوب", subtitle: o.driverDeliveredAt.map { Fmt.date($0) }) { Thumb(path: p, size: 52) }
                    }.buttonStyle(.plain)
                }
            }
        }
        .onAppear(perform: setup)
        .sheet(isPresented: $viewPhoto) { if let p = o.deliveryPhotoPath { PhotoView(path: p) } }
        .errorAlert($error)
    }

    private func setup() {
        guard !loaded else { return }
        loaded = true
        let o = order
        driverId = o.driverId
        address = o.deliveryAddress ?? store.customer(o.customerId)?.address ?? ""
        note = o.driverNote ?? ""
        collect = o.driverId == nil ? (o.deliveryFee > 0 && o.hasBalance) : o.deliveryCollect
        method = o.deliveryMethod ?? .home
        fee = Self.plain(o.deliveryFee)
        tracking = o.carrierTracking ?? ""
    }

    private func save() async {
        saving = true
        do {
            let raw = tracking.trimmingCharacters(in: .whitespacesAndNewlines)
            // Accepts the courier's whole SMS: keeps just the link if there is one.
            let link = raw.range(of: #"https?://\S+"#, options: .regularExpression).map { String(raw[$0]) }
            let trk = link ?? raw
            try await store.updateOrder(order.id, [
                "delivery_method": method.key,
                "delivery_fee": Fmt.parseAmount(fee) ?? 0,
                "carrier_tracking": method.isCourier && !trk.isEmpty ? trk : nil,
            ])
            try await store.setDelivery(order, driverId: driverId, address: address.nilIfEmpty, collect: collect, note: note.nilIfEmpty)
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Returns

struct ReturnView: View {
    let order: Order
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var ids: Set<String> = []
    @State private var refund = ""
    @State private var reason = ""
    @State private var method = "أموال"
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        FormSheet(title: "إرجاع قطع", saveTitle: "تسجيل", saving: saving, onSave: save) {
            Section("القطع المرتجعة") {
                ForEach(order.activeItems) { i in
                    Toggle(isOn: Binding(get: { ids.contains(i.id) }, set: { toggle(i, $0) })) {
                        VStack(alignment: .leading) { Text(i.title); Text(Fmt.omr(i.price)).font(.ghSmall).foregroundStyle(GH.secondary) }
                    }
                }
            }
            Section {
                AmountRow(label: "المبلغ", text: $refund)
                Picker("", selection: $method) {
                    Text("البطاقة").tag("أموال"); Text("تحويل").tag("تحويل بنكي"); Text("نقداً").tag("نقداً"); Text("رصيد").tag("رصيد")
                }.pickerStyle(.segmented)
            } header: { Text("المبلغ المسترجع") } footer: { Text("المدفوع على الطلب: \(Fmt.omr(order.paid)). اكتب 0 إذا ما رجّعت فلوس.") }
            Section("السبب") { FieldRow(label: "السبب", text: $reason, placeholder: "مثلاً: المقاس ما ناسب") }
        }
        .errorAlert($error)
    }

    private func toggle(_ i: OrderItem, _ on: Bool) {
        if on { ids.insert(i.id) } else { ids.remove(i.id) }
        let sum = order.activeItems.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.price }
        let paid = order.paid
        refund = String(format: "%.3f", sum < paid ? sum : max(0, paid))
    }

    private func save() async {
        guard !ids.isEmpty else { error = "اختر القطع المرتجعة"; return }
        saving = true
        do {
            try await Api.shared.post("/ps/orders/\(order.id)/return", [
                "item_ids": Array(ids), "refund": Fmt.parseAmount(refund) ?? 0, "reason": reason.nilIfEmpty, "method": method,
            ])
            await store.refresh()
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Pickers

struct TripPicker: View {
    var current: String?
    let onPick: (String?) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button { onPick(nil); dismiss() } label: { row("بدون رحلة", selected: current == nil) }
                ForEach(store.trips) { t in
                    Button { onPick(t.id); dismiss() } label: { row(t.name, sub: t.destination, selected: current == t.id) }
                }
            }
            .navigationTitle("الرحلة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
        }
    }

    private func row(_ t: String, sub: String? = nil, selected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(t).foregroundStyle(GH.label)
                if let sub { Text(sub).font(.ghSmall).foregroundStyle(GH.secondary) }
            }
            Spacer()
            if selected { Image(systemName: "checkmark").foregroundStyle(GH.burgundy) }
        }
    }
}

struct CustomerPicker: View {
    let onPick: (String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var adding = false

    var body: some View {
        NavigationStack {
            List {
                Button { adding = true } label: { Label("عميل جديد", systemImage: "person.badge.plus") }
                ForEach(filtered) { c in
                    Button { onPick(c.id); dismiss() } label: {
                        HStack(spacing: 10) {
                            Avatar(name: c.name, size: 32)
                            VStack(alignment: .leading) {
                                Text(c.name).foregroundStyle(GH.label)
                                if let p = c.phone { Text(p).font(.ghSmall).foregroundStyle(GH.secondary) }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "بحث بالاسم أو الرقم")
            .navigationTitle("اختر العميل")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
            .sheet(isPresented: $adding) { CustomerFormView { c in onPick(c.id); dismiss() } }
        }
    }

    private var filtered: [Customer] {
        let q = Fmt.normalizeDigits(query).lowercased()
        if q.isEmpty { return store.customers }
        return store.customers.filter { ($0.name + " " + ($0.phone ?? "")).lowercased().contains(q) }
    }
}
