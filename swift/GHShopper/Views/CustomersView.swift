import SwiftUI

struct CustomersView: View {
    var body: some View {
        MasterDetail(emptyIcon: "person.2", emptyText: "اختر عميل من القائمة") { CustomersList() }
    }
}

struct CustomersList: View {
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @State private var query = ""
    @State private var adding = false

    var body: some View {
        let q = Fmt.normalizeDigits(query).lowercased()
        let list = q.isEmpty ? store.customers : store.customers.filter { ($0.name + " " + ($0.phone ?? "")).lowercased().contains(q) }
        ScrollView {
            Group {
                if !store.ready {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else if store.customers.isEmpty {
                    EmptyState(icon: "person.2", title: "ما في عملاء للحين")
                } else {
                    Section_(header: "\(list.count) عميل") {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                                if i > 0 { RowDivider(inset: 60) }
                                row(c)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await store.refresh() }
        .searchable(text: $query, prompt: "بحث بالاسم أو الرقم")
        .ghPage()
        .navigationTitle("العملاء")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "person.badge.plus") } } }
        .sheet(isPresented: $adding) { CustomerFormView { open(.customer($0.id)) } }
    }

    private func row(_ c: Customer) -> some View {
        let orders = store.ordersOf(customer: c.id)
        let owed = orders.reduce(0) { $0 + max(0, $1.remaining) }
        return RouteRow(route: .customer(c.id)) {
            Tile(c.name, subtitle: ([c.phone].compactMap { $0 } + ["\(orders.count) طلب"]).joined(separator: " · "),
                 value: owed > 0.0005 ? Fmt.omr(owed) : nil, valueColor: GH.red) { Avatar(name: c.name) }
        }
    }
}

struct CustomerDetailView: View {
    let customerId: String
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var newOrder = false
    @State private var askDelete = false
    @State private var error: String?
    @State private var toast: String?
    @State private var showAll = false

    var body: some View {
        if let c = store.customer(customerId) { content(c) } else { EmptyState(icon: "person", title: "غير موجود").ghPage() }
    }

    private func content(_ c: Customer) -> some View {
        let orders = store.ordersOf(customer: c.id).sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        let total = orders.reduce(0) { $0 + $1.total }
        let owed = orders.reduce(0) { $0 + max(0, $1.remaining) }
        let balance = orders.reduce(0) { $0 + $1.customerBalance }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    StatCard(icon: "bag.fill", label: "المشتريات", value: Fmt.omr(total), hero: true)
                    StatCard(icon: "exclamationmark.circle.fill", color: GH.red, label: "عليه", value: Fmt.omr(owed))
                }
                if c.loyaltyPoints > 0 || c.loyaltyTier != nil { TierCard(tier: c.loyaltyTier, points: c.loyaltyPoints) }
                if !orders.isEmpty {
                    Section_(header: showAll ? "كل الطلبات · \(orders.count)" : "آخر الطلبات",
                             trailing: orders.count > 3 ? AnyView(Button(showAll ? "أقل" : "الكل · \(orders.count)") { showAll.toggle() }.font(.ghSmall)) : nil) {
                        ForEach(Array((showAll ? orders : Array(orders.prefix(3))).enumerated()), id: \.element.id) { i, o in
                            if i > 0 { RowDivider() }
                            Button { open(.order(o.id)) } label: { OrderRow(order: o, showCustomer: false) }.buttonStyle(.plain)
                        }
                    }
                }
                Section_(header: nil) {
                    if let p = c.phone {
                        Button { if let u = whatsappURL(p) { openURL(u) } } label: {
                            Tile("واتساب", value: p) { IconBox(icon: "bubble.left.fill", color: Color(hex: 0xFF25D366)) }
                        }.buttonStyle(.plain)
                        RowDivider()
                        Button { openURL("tel:\(p)") } label: { Tile("اتصال") { IconBox(icon: "phone.fill", color: GH.green) } }.buttonStyle(.plain)
                        RowDivider()
                    }
                    Tile("النوع", value: c.isMale ? "عميل" : "عميلة", showChevron: false)
                    if let city = c.city { RowDivider(); Tile("المنطقة", value: city, showChevron: false) }
                    if let a = c.address { RowDivider(); Tile("العنوان", subtitle: a, showChevron: false) }
                    RowDivider()
                    Tile("رصيده عندك", value: Fmt.omr(balance), valueColor: balance < -0.0005 ? GH.red : GH.green, showChevron: false)
                }
                Section_(header: "صفحة العميل", footer: "رابط خاص فيه كل طلباته (من التطبيق أو الواتساب أو الموقع) مع الفواتير وإيصالات الشراء.") {
                    if c.phone != nil {
                        Button { portal(c, send: true) } label: { Tile("أرسل له رابط طلباته") { IconBox(icon: "paperplane.fill", color: Color(hex: 0xFF25D366)) } }.buttonStyle(.plain)
                        RowDivider()
                    }
                    Button { portal(c) } label: { Tile("نسخ الرابط") { IconBox(icon: "doc.on.doc.fill", color: GH.blue) } }.buttonStyle(.plain)
                    RowDivider()
                    Button { portal(c, reset: true) } label: { Tile("تغيير الرابط", subtitle: "الرابط القديم يتوقف") { IconBox(icon: "arrow.2.circlepath", color: GH.red) } }.buttonStyle(.plain)
                }
                if let n = c.notes {
                    Section_(header: "ملاحظات") { Text(n).padding(16).frame(maxWidth: .infinity, alignment: .leading) }
                }
                if orders.isEmpty { EmptyState(icon: "doc.text", title: "ما عنده طلبات") }
                Button("حذف العميل", role: .destructive) {
                    if orders.isEmpty { askDelete = true } else { error = "عنده طلبات. احذف الطلبات أول." }
                }
                .frame(maxWidth: .infinity).padding(.top, 10)
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "طلب جديد له", icon: "plus") { newOrder = true }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity).background(.bar)
        }
        .navigationTitle(c.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("تعديل") { editing = true } } }
        .sheet(isPresented: $editing) { CustomerFormView(customer: c) }
        .sheet(isPresented: $newOrder) { OrderFormView(customerId: c.id) { open(.order($0)) } }
        .confirmationDialog("حذف \(c.name)؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                Task { do { try await store.deleteCustomer(c.id); dismiss() } catch { self.error = error.localizedDescription } }
            }
        }
        .overlay(alignment: .top) { ToastView(text: $toast) }
        .errorAlert($error)
    }

    private func portal(_ c: Customer, send: Bool = false, reset: Bool = false) {
        Task {
            do {
                let url = try await store.customerPortalLink(c.id, reset: reset)
                if send {
                    let first = c.name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
                    let msg = "مرحبا \(first) 🤍\nهذي صفحتك الخاصة في GH Shopper، فيها كل طلباتك والفواتير وإيصالات الشراء:\n\(url)\nالرابط خاص فيك، لا تشاركه مع أحد."
                    if let u = whatsappURL(c.phone, text: msg) { openURL(u) }
                } else {
                    UIPasteboard.general.string = url
                    toast = reset ? "غيّرت الرابط ونسخته" : "نسخت الرابط"
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - Loyalty

private let tiers: [(key: String, ar: String, min: Int, color: Color)] = [
    ("beige", "بيج", 0, Color(hex: 0xFFD9C4A3)),
    ("burgundy", "عنابي", 20000, Color(hex: 0xFF5C0A16)),
    ("black", "أسود", 50000, Color(hex: 0xFF111111)),
]

func tierIndex(_ tier: String?, _ points: Int) -> Int {
    let t = (tier ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    if let i = tiers.firstIndex(where: { $0.key == t || $0.ar == t }) { return i }
    return tiers.lastIndex { points >= $0.min } ?? 0
}

struct TierCard: View {
    let tier: String?
    let points: Int
    var body: some View {
        let i = tierIndex(tier, points)
        let t = tiers[i]
        let next = i + 1 < tiers.count ? tiers[i + 1] : nil
        let light = i == 0
        let fg = light ? Color(hex: 0xFF3A2414) : Color(hex: 0xFFF3E6CC)
        let progress = next.map { min(1, max(0, Double(points - t.min) / Double($0.min - t.min))) } ?? 1
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("GH PRIVILEGE").font(Font_.plex(11, .semibold)).tracking(2.4).foregroundStyle(fg.opacity(0.7))
                Spacer()
                Image(systemName: "star.circle.fill").font(.system(size: 22)).foregroundStyle(light ? GH.burgundy : Color(hex: 0xFFC9A465))
            }
            Text("فئة \(t.ar)").font(Font_.plex(22, .bold)).foregroundStyle(fg)
            Text("\(points.formatted()) نقطة").font(Font_.plex(15, .medium)).foregroundStyle(fg.opacity(0.86))
            ProgressView(value: progress).tint(light ? GH.burgundy : Color(hex: 0xFFC9A465)).padding(.top, 6)
            if let next { Text("باقي \((next.min - points).formatted()) نقطة لفئة \(next.ar)").font(.ghSmall).foregroundStyle(fg.opacity(0.8)) }
        }
        .padding(18)
        .background(t.color, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(hex: 0x55C9A465)))
    }
}

// MARK: - Form

struct CustomerFormView: View {
    var customer: Customer?
    var onSaved: (Customer) -> Void = { _ in }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var city = ""
    @State private var address = ""
    @State private var notes = ""
    @State private var male = false
    @State private var saving = false
    @State private var error: String?

    init(customer: Customer? = nil, onSaved: @escaping (Customer) -> Void = { _ in }) {
        self.customer = customer
        self.onSaved = onSaved
        _name = State(initialValue: customer?.name ?? "")
        _phone = State(initialValue: customer?.phone ?? "")
        _city = State(initialValue: customer?.city ?? "")
        _address = State(initialValue: customer?.address ?? "")
        _notes = State(initialValue: customer?.notes ?? "")
        _male = State(initialValue: customer?.isMale ?? false)
    }

    var body: some View {
        FormSheet(title: customer == nil ? "عميل جديد" : "تعديل العميل", saving: saving, onSave: save) {
            Section {
                Picker("", selection: $male) { Text("عميلة").tag(false); Text("عميل").tag(true) }.pickerStyle(.segmented)
                FieldRow(label: "الاسم", text: $name)
                FieldRow(label: "الجوال", text: $phone, placeholder: "9xxxxxxx", keyboard: .phonePad)
                FieldRow(label: "المنطقة", text: $city, placeholder: "اختياري")
                FieldRow(label: "العنوان", text: $address, placeholder: "اختياري")
            }
            Section("ملاحظات") { TextField("اختياري", text: $notes, axis: .vertical).lineLimit(2...6) }
        }
        .errorAlert($error)
    }

    private func save() async {
        guard let n = name.nilIfEmpty else { error = "اكتب الاسم"; return }
        saving = true
        do {
            let c = try await store.saveCustomer(id: customer?.id, name: n, phone: phone.nilIfEmpty, city: city.nilIfEmpty,
                                                 address: address.nilIfEmpty, notes: notes.nilIfEmpty, isMale: male)
            dismiss()
            onSaved(c)
        } catch { saving = false; self.error = error.localizedDescription }
    }
}
