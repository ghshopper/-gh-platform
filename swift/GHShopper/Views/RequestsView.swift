import SwiftUI

/// Customers' "find me this piece" requests (app and website).
struct RequestsView: View {
    var body: some View {
        MasterDetail(emptyIcon: "sparkles", emptyText: "اختر طلب قطعة") { RequestsList() }
    }
}

struct RequestsList: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let open = store.requests.filter(\.isOpen)
        let done = store.requests.filter { !$0.isOpen }
        ScrollView {
            VStack(spacing: 16) {
                if store.requests.isEmpty {
                    EmptyState(icon: "sparkles", title: "ما في طلبات", message: "لما عميل يطلب قطعة من التطبيق أو الموقع تطلع هنا.")
                }
                if !open.isEmpty { group("تنتظرك · \(open.count)", open) }
                if !done.isEmpty { group("آخر ٣٠ يوم", done) }
            }
            .padding(16)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("طلبات القطع")
    }

    private func group(_ title: String, _ list: [PieceRequest]) -> some View {
        Section_(header: title) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                if i > 0 { RowDivider(inset: 70) }
                RouteRow(route: .request(r.id)) { RequestTile(request: r) }
            }
        }
    }
}

struct RequestTile: View {
    let request: PieceRequest
    var body: some View {
        Tile(title: request.name, subtitle: "\(request.customerName) · \(Fmt.date(request.createdAt))") {
            RemotePhoto(url: request.imageUrl, size: 44)
        } trailing: {
            Badge(request.statusLabel, color: request.statusColor)
        }
    }
}

struct RemotePhoto: View {
    let url: String?
    var size: CGFloat = 44
    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: {
            Image(systemName: "photo").font(.system(size: size * 0.4)).foregroundStyle(GH.gold)
        }
        .frame(width: size, height: size)
        .background(GH.sand)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }
}

struct RequestDetailView: View {
    let requestId: String
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @State private var converting = false
    @State private var error: String?
    @State private var created: (orderId: String, payUrl: String)?
    @State private var message: MsgTemplate?
    @State private var messageOrder: Order?

    var body: some View {
        if let r = store.requests.first(where: { $0.id == requestId }) { content(r) } else {
            EmptyState(icon: "doc.text", title: "الطلب غير موجود").ghPage()
        }
    }

    private func content(_ r: PieceRequest) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let u = r.imageUrl {
                    AsyncImage(url: URL(string: u)) { $0.resizable().scaledToFill() } placeholder: { GH.sand }
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit).frame(maxWidth: 480)
                        .clipShape(RoundedRectangle(cornerRadius: 16)).frame(maxWidth: .infinity)
                }
                Section_(header: nil) {
                    Tile(title: r.name, subtitle: [r.brand, r.category].compactMap { $0 }.joined(separator: " · "), showChevron: false) {
                        EmptyView()
                    } trailing: { Badge(r.statusLabel, color: r.statusColor) }
                    if let d = r.description { Text(d).padding(.horizontal, 14).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading) }
                    if let u = r.url {
                        RowDivider()
                        Button { openURL(u) } label: { Tile("رابط القطعة", subtitle: u) { IconBox(icon: "link", color: GH.blue) } }.buttonStyle(.plain)
                    }
                }
                Section_(header: "العميل") {
                    Tile(r.customerName, subtitle: r.customerPhone, showChevron: false) { Avatar(name: r.customerName, size: 32) }
                    if let link = whatsappURL(r.customerPhone) {
                        RowDivider()
                        Button { openURL(link) } label: { Tile("واتساب") { IconBox(icon: "bubble.left.fill", color: Color(hex: 0xFF25D366)) } }.buttonStyle(.plain)
                    }
                }
                if r.isOpen {
                    Section_(header: "الحالة") {
                        if r.status == "pending" {
                            Button { status(r, "reviewing") } label: { Tile("أبحث عنها") { IconBox(icon: "magnifyingglass", color: GH.amber) } }.buttonStyle(.plain)
                            RowDivider()
                        }
                        Button { status(r, "not_found") } label: { Tile("غير متوفرة") { IconBox(icon: "xmark", color: GH.red) } }.buttonStyle(.plain)
                    }
                }
                Text("وصل \(Fmt.date(r.createdAt))").font(.ghSmall).foregroundStyle(GH.secondary).padding(.horizontal, 6)
            }
            .padding(16)
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .navigationTitle("طلب قطعة")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Group {
                if r.status == "ordered", let oid = r.orderId {
                    PrimaryButton(title: "فتح الطلب", icon: "doc.text") { open(.order(oid)) }
                } else if r.isOpen {
                    PrimaryButton(title: "تحويل لطلب للعميل", icon: "arrow.left.arrow.right") { converting = true }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $converting) { ConvertRequestView(request: r) { created = $0 } }
        .sheet(item: $message) { t in if let o = messageOrder { MessageView(order: o, template: t) } }
        .alert("تم إنشاء الطلب", isPresented: Binding(get: { created != nil }, set: { if !$0 { created = nil } })) {
            Button("لا", role: .cancel) { if let c = created { open(.order(c.orderId)) } }
            Button("أرسل") {
                if let c = created, let o = store.order(c.orderId) { messageOrder = o; message = payLinkTemplate(c.payUrl) }
            }
        } message: { Text("ترسل للعميل رابط الدفع على واتساب؟") }
        .errorAlert($error)
    }

    private func status(_ r: PieceRequest, _ s: String) {
        Task { do { try await store.setRequestStatus(r.id, s) } catch { self.error = error.localizedDescription } }
    }
}

/// Price and delivery for the found piece; creates the customer's order.
struct ConvertRequestView: View {
    let request: PieceRequest
    let onDone: ((orderId: String, payUrl: String)) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var brand: String
    @State private var name: String
    @State private var details = ""
    @State private var price = ""
    @State private var delivery = ""
    @State private var deposit = ""
    @State private var method: DeliveryMethod = .home
    @State private var depositMethod = paymentMethods[0]
    @State private var notify = true
    @State private var saving = false
    @State private var error: String?

    init(request: PieceRequest, onDone: @escaping ((orderId: String, payUrl: String)) -> Void) {
        self.request = request
        self.onDone = onDone
        _brand = State(initialValue: request.brand ?? "")
        _name = State(initialValue: request.name)
    }

    var body: some View {
        let p = Fmt.parseAmount(price) ?? 0, d = Fmt.parseAmount(delivery) ?? 0
        FormSheet(title: "تحويل لطلب", saveTitle: "إنشاء", saving: saving, onSave: save) {
            Section("القطعة · لـ \(request.customerName)") {
                FieldRow(label: "البراند", text: $brand, placeholder: "Chanel")
                FieldRow(label: "القطعة", text: $name)
                FieldRow(label: "التفاصيل", text: $details, placeholder: "المقاس، اللون…")
                AmountRow(label: "السعر للعميل", text: $price)
            }
            Section("التوصيل والعربون") {
                DeliveryPicker(value: $method).onChange(of: method) { _, m in delivery = numText(store.settings.fee(for: m), digits: 3) }
                AmountRow(label: "رسوم التوصيل", text: $delivery)
                AmountRow(label: "العربون المستلم", text: $deposit)
                Picker("طريقة العربون", selection: $depositMethod) { ForEach(paymentMethods, id: \.self) { Text($0) } }
            }
            Section {
                Toggle("إشعار للعميل في التطبيق", isOn: $notify)
            } footer: { Text("الطلب يدخل الطلبات هنا، ويطلع للعميل في «طلباتي» في التطبيق والموقع مع زر الدفع.") }
            Section {
                LabeledContent("القطعة", value: Fmt.omr(p))
                LabeledContent("التوصيل", value: Fmt.omr(d))
                LabeledContent("الإجمالي", value: Fmt.omr(p + d)).bold().foregroundStyle(GH.burgundy)
            }
        }
        .onAppear { if delivery.isEmpty { delivery = numText(store.settings.fee(for: method), digits: 3) } }
        .errorAlert($error)
    }

    private func save() async {
        let p = Fmt.parseAmount(price) ?? 0
        guard let n = name.nilIfEmpty, p > 0 else { error = "اكتب اسم القطعة وسعرها"; return }
        saving = true
        do {
            let res = try await store.convertRequest(request.id, [
                "brand": brand.nilIfEmpty, "name": n, "details": details.nilIfEmpty, "price": p,
                "delivery_fee": Fmt.parseAmount(delivery) ?? 0, "delivery_method": method.key,
                "deposit": Fmt.parseAmount(deposit) ?? 0, "deposit_method": depositMethod, "notify": notify,
            ])
            dismiss()
            onDone(res)
        } catch { saving = false; self.error = error.localizedDescription }
    }
}
