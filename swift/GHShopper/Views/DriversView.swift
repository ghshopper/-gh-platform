import SwiftUI

private func randomPassword() -> String { (0..<6).map { _ in String(Int.random(in: 0...9)) }.joined() }
func displayPhone(_ d: String?) -> String {
    guard let d else { return "" }
    return d.hasPrefix("968") && d.count == 11 ? String(d.dropFirst(3)) : d
}

struct DriversView: View {
    var body: some View { MasterDetail(emptyIcon: "car", emptyText: "اختر مندوب") { DriversList() } }
}

struct DriversList: View {
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack {
                if store.drivers.isEmpty {
                    EmptyState(icon: "car", title: "ما في مناديب", message: "أضف مندوب، وهو يدخل التطبيق برقمه وكلمة مرور. يشوف بس الطلبات اللي تسندها له.")
                } else {
                    Section_(header: nil) {
                        ForEach(Array(store.drivers.enumerated()), id: \.element.id) { i, d in
                            if i > 0 { RowDivider(inset: 60) }
                            let active = store.orders.filter { $0.driverId == d.id && $0.driverStatus != .delivered }.count
                            RouteRow(route: .driver(d.id)) {
                                Tile(d.name, subtitle: ([displayPhone(d.phone)] + (d.active ? [] : ["موقوف"])).filter { !$0.isEmpty }.joined(separator: " · "),
                                     value: active > 0 ? "\(active) طلب" : nil, valueColor: GH.blue) { Avatar(name: d.name) }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("المناديب")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "person.badge.plus") } } }
        .sheet(isPresented: $adding) { DriverFormView() }
    }
}

struct DriverFormView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var password = randomPassword()
    @State private var saving = false
    @State private var error: String?
    @State private var share: LoginShare?

    var body: some View {
        FormSheet(title: "مندوب جديد", saveTitle: "إضافة", saving: saving, onSave: save) {
            Section {
                FieldRow(label: "الاسم", text: $name)
                FieldRow(label: "الجوال", text: $phone, placeholder: "9XXXXXXX", keyboard: .phonePad)
                FieldRow(label: "كلمة المرور", text: $password, keyboard: .numberPad)
            } footer: { Text("المندوب يحمّل نفس التطبيق ويدخل برقم جواله وكلمة المرور هذي.") }
        }
        .loginShare($share) { dismiss() }
        .errorAlert($error)
    }

    private func save() async {
        let p = Fmt.normalizeDigits(phone).filter(\.isNumber)
        guard let n = name.nilIfEmpty, p.count >= 8 else { error = "اكتب الاسم ورقم الجوال"; return }
        guard password.count >= 6 else { error = "كلمة المرور ٦ خانات على الأقل"; return }
        saving = true
        do {
            try await store.createDriver(name: n, phone: p, password: password)
            saving = false
            share = LoginShare(name: n, phone: p, password: password)
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

/// Login details to send to a driver.
struct LoginShare: Identifiable {
    var id: String { phone + password }
    let name: String, phone: String, password: String
    var message: String {
        "هلا \(name) 👋\nهذي بيانات دخولك لتطبيق GH Shopper للتوصيل:\nالرقم: \(displayPhone(phone.count == 8 ? "968" + phone : phone))\nكلمة المرور: \(password)"
    }
}

extension View {
    /// Offers to send the driver their login on WhatsApp or copy it.
    func loginShare(_ share: Binding<LoginShare?>, done: @escaping () -> Void = {}) -> some View {
        confirmationDialog("تم: \(share.wrappedValue?.name ?? "")", isPresented: Binding(get: { share.wrappedValue != nil }, set: { if !$0 { share.wrappedValue = nil; done() } }), titleVisibility: .visible) {
            Button("إرسال واتساب") {
                if let s = share.wrappedValue {
                    let enc = s.message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    openURL("https://wa.me/\(Fmt.waPhone(s.phone) ?? "")?text=\(enc)")
                }
            }
            Button("نسخ") { UIPasteboard.general.string = share.wrappedValue?.message }
        } message: { Text("أرسل له بيانات الدخول؟") }
    }
}

struct DriverDetailView: View {
    let driverId: String
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @Environment(\.dismiss) private var dismiss
    @State private var share: LoginShare?
    @State private var askDelete = false
    @State private var error: String?

    var body: some View {
        if let d = store.driver(driverId) { content(d) } else { EmptyState(icon: "person", title: "غير موجود").ghPage() }
    }

    private func content(_ d: Driver) -> some View {
        let orders = store.orders.filter { $0.driverId == d.id }
        let openOrders = orders.filter { $0.driverStatus != .delivered }
        let done = orders.filter { $0.driverStatus == .delivered }
        let collect = openOrders.filter(\.deliveryCollect).reduce(0) { $0 + $1.deliveryFee }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    StatCard(icon: "car.fill", label: "طلبات معه", value: "\(openOrders.count)", hero: true)
                    StatCard(icon: "banknote.fill", color: GH.amber, label: "توصيل يحصّله", value: Fmt.omr(collect))
                }
                AdminDriverMoney(driverId: d.id)
                Section_(header: nil) {
                    Button { if let u = whatsappURL(d.phone) { openURL(u) } } label: {
                        Tile("واتساب", value: displayPhone(d.phone)) { IconBox(icon: "bubble.left.fill", color: Color(hex: 0xFF25D366)) }
                    }.buttonStyle(.plain)
                    RowDivider()
                    Toggle(isOn: Binding(get: { d.active }, set: { v in Task { try? await store.saveDriver(d.id, active: v) } })) {
                        VStack(alignment: .leading) {
                            Text("الحساب شغّال")
                            if !d.active { Text("ما يقدر يشوف أي طلب").font(.ghSmall).foregroundStyle(GH.secondary) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    RowDivider()
                    Button { resetPassword(d) } label: { Tile("كلمة مرور جديدة") { IconBox(icon: "lock.rotation", color: GH.purple) } }.buttonStyle(.plain)
                }
                if !openOrders.isEmpty { deliveries("معه الحين", openOrders) }
                if !done.isEmpty { deliveries("سلّمها", Array(done.prefix(20))) }
                Button("حذف المندوب", role: .destructive) { askDelete = true }.frame(maxWidth: .infinity).padding(.top, 10)
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .navigationTitle(d.name)
        .navigationBarTitleDisplayMode(.inline)
        .loginShare($share)
        .confirmationDialog("حذف \(d.name)؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { Task { do { try await store.deleteDriver(d.id); dismiss() } catch { self.error = error.localizedDescription } } }
        } message: { Text("يتسكّر حسابه، والطلبات تبقى عندك.") }
        .errorAlert($error)
    }

    private func deliveries(_ title: String, _ list: [Order]) -> some View {
        Section_(header: title) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, o in
                if i > 0 { RowDivider() }
                Button { open(.order(o.id)) } label: {
                    Tile(title: store.customerName(o),
                         subtitle: ([o.invoiceNo] + (o.deliveryCollect && o.deliveryFee > 0 ? ["يحصّل \(Fmt.omr(o.deliveryFee))"] : [])).joined(separator: " · ")) {
                        if let p = o.deliveryPhotoPath { Thumb(path: p, size: 38) } else { Avatar(name: store.customerName(o), size: 34) }
                    } trailing: {
                        if let s = o.driverStatus { Badge(s.label, color: s.color) }
                    }
                }.buttonStyle(.plain)
            }
        }
    }

    private func resetPassword(_ d: Driver) {
        let pw = randomPassword()
        Task {
            do { try await store.setDriverPassword(d.id, pw); share = LoginShare(name: d.name, phone: d.phone ?? "", password: pw) }
            catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - A driver's money

struct DriverAccount {
    let j: J
    var rate: Double { j["pay_per_delivery"].num }
    var monthDeliveries: Int { j["month_deliveries"].int ?? 0 }
    var monthEarned: Double { j["month_earned"].num }
    var collected: Double { j["collected"].num }
    var handed: Double { j["handed"].num }
    var cash: Double { j["cash_with_driver"].num }
    var earned: Double { j["earned"].num }
    var paid: Double { j["paid"].num }
    var owed: Double { j["owed_to_driver"].num }
    /// > 0: the driver hands this to us · < 0: we transfer it to him.
    var net: Double { j["net"].num }
    var entries: [DriverEntry] { j["entries"].array.map(DriverEntry.init) }
    var recent: [PastDelivery] { j["recent"].array.map(PastDelivery.init) }
}

struct DriverEntry: Identifiable {
    let j: J
    var id: String { j["id"].str }
    var isHandover: Bool { j["type"].string == "handover" }
    var amount: Double { j["amount"].num }
    var note: String? { j["note"].string?.nilIfEmpty }
    var date: Date? { j["on_date"].date }
}

struct PastDelivery: Identifiable {
    let j: J
    var id: String { j["id"].str }
    var customer: String { j["customer_name"].str }
    var city: String? { j["customer_city"].string }
    var at: Date? { j["delivered_at"].date }
    var collected: Double { j["collected"].num }
    var pay: Double { j["pay"].num }
    var invoiceNo: String { j["ref_no"].string ?? invoiceNumber(j["order_no"].int ?? 0, j["created_at"].date) }
}

/// Who owes whom (flat brand card).
struct DriverBalanceCard: View {
    let a: DriverAccount
    var forDriver = true
    var body: some View {
        let net = a.net
        let settled = abs(net) < 0.0005
        let title = settled ? "الحساب صافي ✓" : (net > 0 ? (forDriver ? "سلّم لنا" : "يسلّم لنا") : (forDriver ? "بنحوّل لك" : "نحوّل له"))
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Font_.plex(14, .medium)).foregroundStyle(GH.goldLight)
            Text(Fmt.omr(settled ? 0 : abs(net))).font(Font_.plex(30, .bold).monospacedDigit()).foregroundStyle(.white)
            HStack(spacing: 12) {
                mini(forDriver ? "كاش عندك لنا" : "كاش عنده لنا", Fmt.omr(a.cash), forDriver ? "حصّلته من العملاء ولسا ما سلّمته" : "حصّله من العملاء ولسا ما سلّمه")
                Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 44)
                mini(forDriver ? "لك عندنا" : "له عندنا", Fmt.omr(a.owed), a.rate > 0 ? "\(Fmt.omr(a.rate)) لكل توصيلة" : "أجرة التوصيل")
            }
            .padding(.top, 10)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GH.burgundyDeep, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func mini(_ label: String, _ value: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Font_.plex(12.5)).foregroundStyle(GH.goldLight)
            Text(value).font(Font_.plex(18, .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(hint).font(Font_.plex(11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AdminDriverMoney: View {
    let driverId: String
    @State private var account: DriverAccount?
    @State private var error: String?
    @State private var entryType: String?
    @State private var amount = ""
    @State private var note = ""
    @State private var editRate = false
    @State private var rateText = ""
    @State private var deleting: DriverEntry?

    var body: some View {
        Group {
            if let a = account {
                VStack(spacing: 12) {
                    DriverBalanceCard(a: a, forDriver: false)
                    HStack(spacing: 10) {
                        button("استلمت منه", "arrow.up.circle") { start("handover", a) }
                        button("حوّلت له", "arrow.down.circle") { start("payout", a) }
                    }
                    Section_(header: "الحساب") {
                        Button { rateText = a.rate > 0 ? String(format: "%.3f", a.rate) : ""; editRate = true } label: {
                            Tile("أجرة التوصيلة", value: a.rate > 0 ? Fmt.omr(a.rate) : "حدّدها") { IconBox(icon: "banknote", color: GH.gold) }
                        }.buttonStyle(.plain)
                        KV("توصيلات هالشهر", "\(a.monthDeliveries)")
                        KV("أجرته هالشهر", Fmt.omr(a.monthEarned))
                        KV("كل اللي حصّله من العملاء", Fmt.omr(a.collected))
                        KV("سلّمه لنا", Fmt.omr(a.handed))
                        KV("كل أجرته", Fmt.omr(a.earned))
                        KV("حوّلنا له", Fmt.omr(a.paid))
                    }
                    if !a.entries.isEmpty {
                        Section_(header: "التسليم والتحويلات", footer: "اضغط على قيد عشان تحذفه.") {
                            ForEach(Array(a.entries.enumerated()), id: \.element.id) { i, e in
                                if i > 0 { RowDivider() }
                                Button { deleting = e } label: { DriverEntryTile(e: e, forDriver: false) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else if let error {
                Section_(header: nil) { Button { Task { await load() } } label: { Tile("ما قدرنا نجيب الحساب", subtitle: error) }.buttonStyle(.plain) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding()
            }
        }
        .task { await load() }
        .alert(entryType == "handover" ? "استلمت منه كاش" : "حوّلت له", isPresented: Binding(get: { entryType != nil }, set: { if !$0 { entryType = nil } })) {
            TextField("المبلغ", text: $amount).keyboardType(.decimalPad)
            TextField("ملاحظة (اختياري)", text: $note)
            Button("إلغاء", role: .cancel) {}
            Button("حفظ") { let t = entryType ?? "handover"; Task { await saveEntry(t) } }
        } message: { Text(entryType == "handover" ? "الكاش اللي حصّله من العملاء وسلّمه لك." : "أجرة التوصيل اللي حوّلتها له.") }
        .alert("أجرة التوصيلة", isPresented: $editRate) {
            TextField("لكل توصيلة", text: $rateText).keyboardType(.decimalPad)
            Button("إلغاء", role: .cancel) {}
            Button("حفظ") { Task { await saveRate() } }
        } message: { Text("تنحسب له مع كل توصيلة يسلّمها من الحين. التوصيلات القديمة تبقى على أجرتها.") }
        .confirmationDialog("حذف هذا القيد؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) { if let e = deleting { Task { await remove(e) } } }
        } message: { Text(deleting.map { "\(Fmt.omr($0.amount)) · \(Fmt.date($0.date))" } ?? "") }
    }

    private func button(_ t: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(t, systemImage: icon).font(.ghHeadline).frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(GH.card, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(GH.border))
        }.buttonStyle(.plain)
    }

    private func start(_ type: String, _ a: DriverAccount) {
        let v = type == "handover" ? a.cash : a.owed
        amount = v > 0 ? String(format: "%.3f", v) : ""
        note = ""
        entryType = type
    }

    private func load() async {
        do { account = DriverAccount(j: J(try await Api.shared.get("/ps/drivers/\(driverId)/account"))) } catch { self.error = error.localizedDescription }
    }

    private func saveEntry(_ type: String) async {
        guard let v = Fmt.parseAmount(amount), v > 0 else { error = "اكتب المبلغ"; return }
        var body: [String: Any?] = ["type": type, "amount": v]
        if let n = note.nilIfEmpty { body["note"] = n }
        do { account = DriverAccount(j: J(try await Api.shared.post("/ps/drivers/\(driverId)/entries", body))) } catch { self.error = error.localizedDescription }
    }

    private func saveRate() async {
        do {
            try await Api.shared.put("/ps/drivers/\(driverId)", ["pay_per_delivery": Fmt.parseAmount(rateText) ?? 0])
            await load()
        } catch { self.error = error.localizedDescription }
    }

    private func remove(_ e: DriverEntry) async {
        do { account = DriverAccount(j: J(try await Api.shared.delete("/ps/drivers/\(driverId)/entries/\(e.id)"))) } catch { self.error = error.localizedDescription }
    }
}

struct DriverEntryTile: View {
    let e: DriverEntry
    var forDriver = true
    var body: some View {
        Tile(e.isHandover ? (forDriver ? "سلّمت لنا كاش" : "استلمنا منه كاش") : (forDriver ? "حوّلنا لك" : "حوّلنا له"),
             subtitle: ([Fmt.date(e.date)] + [e.note].compactMap { $0 }).joined(separator: " · "),
             value: Fmt.omr(e.amount), valueColor: e.isHandover ? GH.green : GH.blue, showChevron: false) {
            IconBox(icon: e.isHandover ? "arrow.up.circle.fill" : "arrow.down.circle.fill", color: e.isHandover ? GH.green : GH.blue)
        }
    }
}

struct PastDeliveryTile: View {
    let d: PastDelivery
    var body: some View {
        Tile(d.customer, subtitle: ([Fmt.date(d.at)] + [d.city?.nilIfEmpty].compactMap { $0 } + (d.collected > 0 ? ["حصّل \(Fmt.omr(d.collected))"] : [])).joined(separator: " · "),
             value: d.pay > 0 ? "+\(Fmt.omr(d.pay))" : nil, valueColor: GH.green, showChevron: false) { Avatar(name: d.customer, size: 34) }
    }
}
