import SwiftUI
import PhotosUI

// MARK: - New order

struct OrderFormView: View {
    var onCreated: (String) -> Void = { _ in }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    struct Draft: Identifiable {
        let id = UUID()
        var brand = "", name = "", details = ""
        var price = PriceDraft()
    }

    @State private var customerId: String?
    @State private var tripId: String?
    @State private var items = [Draft()]
    @State private var method: DeliveryMethod = .home
    @State private var delivery = ""
    @State private var deposit = ""
    @State private var payMethod = paymentMethods[0]
    @State private var notes = ""
    @State private var saving = false
    @State private var error: String?
    @State private var pickCustomer = false

    init(customerId: String? = nil, tripId: String? = nil, onCreated: @escaping (String) -> Void = { _ in }) {
        self.onCreated = onCreated
        _customerId = State(initialValue: customerId)
        _tripId = State(initialValue: tripId)
    }

    private var itemsTotal: Double { items.reduce(0) { $0 + $1.price.omrValue } }

    var body: some View {
        FormSheet(title: "طلب جديد", saving: saving, onSave: save) {
            Section {
                Button { pickCustomer = true } label: {
                    HStack {
                        Text("العميل").foregroundStyle(GH.secondary)
                        Spacer()
                        Text(store.customer(customerId)?.name ?? "اختر").foregroundStyle(customerId == nil ? GH.burgundy : GH.label)
                    }
                }
                Picker("الرحلة", selection: $tripId) {
                    Text("بدون").tag(String?.none)
                    ForEach(store.trips) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
            ForEach($items) { $d in
                Section {
                    FieldRow(label: "البراند", text: $d.brand, placeholder: "Dior")
                    FieldRow(label: "القطعة", text: $d.name, placeholder: "Lady Dior")
                    FieldRow(label: "التفاصيل", text: $d.details, placeholder: "اختياري")
                    PriceFields(draft: $d.price)
                } header: {
                    HStack {
                        Text("القطعة \((items.firstIndex { $0.id == d.id } ?? 0) + 1)")
                        Spacer()
                        if items.count > 1 {
                            Button("حذف", role: .destructive) { items.removeAll { $0.id == d.id } }.font(.ghSmall)
                        }
                    }
                }
            }
            Section { Button { items.append(Draft()) } label: { Label("قطعة ثانية", systemImage: "plus") } }
            Section("التوصيل والعربون") {
                DeliveryPicker(value: $method)
                    .onChange(of: method) { _, m in delivery = numText(store.settings.fee(for: m), digits: 3) }
                AmountRow(label: "رسوم التوصيل", text: $delivery)
                AmountRow(label: "العربون", text: $deposit)
                Picker("طريقة الدفع", selection: $payMethod) { ForEach(paymentMethods, id: \.self) { Text($0) } }
            }
            Section("ملاحظات") { TextField("اختياري", text: $notes, axis: .vertical) }
            Section {
                LabeledContent("مجموع القطع", value: Fmt.omr(itemsTotal))
                LabeledContent("الإجمالي", value: Fmt.omr(itemsTotal + (Fmt.parseAmount(delivery) ?? 0))).bold()
            }
        }
        .onAppear { if delivery.isEmpty { delivery = numText(store.settings.fee(for: method), digits: 3) } }
        .sheet(isPresented: $pickCustomer) { CustomerPicker { customerId = $0 } }
        .errorAlert($error)
    }

    private func save() async {
        guard let customerId else { error = "اختر العميل أول"; return }
        let rows: [[String: Any?]] = items.filter { $0.name.nilIfEmpty != nil }.map { d in
            var r: [String: Any?] = ["name": d.name.nilIfEmpty, "brand": d.brand.nilIfEmpty, "details": d.details.nilIfEmpty]
            d.price.fields.forEach { r[$0.key] = $0.value }
            return r
        }
        guard !rows.isEmpty else { error = "أضف قطعة وحدة على الأقل"; return }
        saving = true
        do {
            let id = try await store.createOrder(customerId: customerId, tripId: tripId, deliveryFee: Fmt.parseAmount(delivery) ?? 0,
                                                 deliveryMethod: method.key, notes: notes.nilIfEmpty, items: rows,
                                                 deposit: Fmt.parseAmount(deposit) ?? 0, depositMethod: payMethod)
            items.forEach { $0.price.remember() }
            dismiss()
            onCreated(id)
        } catch {
            saving = false
            self.error = error.localizedDescription
        }
    }
}

/// Who carries it: our driver, or Genacom (door or their office). Gulf orders
/// only switch company.
struct DeliveryPicker: View {
    @Binding var value: DeliveryMethod
    var body: some View {
        if value.isGulf {
            Picker("", selection: $value) {
                Text("جيناكم · خليجي").tag(DeliveryMethod.gccGenacom)
                Text("DHL · خليجي").tag(DeliveryMethod.gccDhl)
            }.pickerStyle(.segmented)
        } else {
            let carrier = value.carrier
            Picker("", selection: Binding(get: { carrier }, set: { value = .of($0, branch: value.toBranch) })) {
                ForEach(Carrier.allCases.filter { ($0 != .nool || carrier == .nool) && $0 != .dhl }, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
            if carrier != .own {
                Picker("", selection: Binding(get: { value.toBranch }, set: { value = .of(carrier, branch: $0) })) {
                    Text("لباب البيت").tag(false)
                    Text("من مكتبهم").tag(true)
                }.pickerStyle(.segmented)
            }
        }
    }
}

// MARK: - Item add / edit

struct ItemFormView: View {
    let orderId: String
    var item: OrderItem?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var brand = ""
    @State private var name = ""
    @State private var details = ""
    @State private var price = PriceDraft()
    @State private var saving = false
    @State private var error: String?

    init(orderId: String, item: OrderItem? = nil) {
        self.orderId = orderId
        self.item = item
        _brand = State(initialValue: item?.brand ?? "")
        _name = State(initialValue: item?.name ?? "")
        _details = State(initialValue: item?.details ?? "")
        _price = State(initialValue: PriceDraft(item: item))
    }

    var body: some View {
        FormSheet(title: item == nil ? "قطعة جديدة" : "تعديل القطعة", saving: saving, onSave: save) {
            Section {
                FieldRow(label: "البراند", text: $brand, placeholder: "Dior")
                FieldRow(label: "القطعة", text: $name, placeholder: "Lady Dior")
                FieldRow(label: "التفاصيل", text: $details, placeholder: "اختياري")
            }
            Section {
                PriceFields(draft: $price)
            } header: { Text("سعر البيع") } footer: {
                Text("سعر البيع للعميل شامل العمولة. سعر الشراء تسجله لما تشتريها.")
            }
        }
        .errorAlert($error)
    }

    private func save() async {
        guard let n = name.nilIfEmpty else { error = "اكتب اسم القطعة"; return }
        saving = true
        do {
            try await store.saveItem(id: item?.id, orderId: orderId, name: n, brand: brand.nilIfEmpty, details: details.nilIfEmpty,
                                     price: price.omrValue, pricing: price.fields)
            price.remember()
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Record purchase

struct PurchaseFormView: View {
    let item: OrderItem
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("gh_last_place") private var lastPlace = PurchasePlace.boutiqueEu.rawValue
    @State private var place: PurchasePlace = .boutiqueEu
    @State private var currency = "EUR"
    @State private var price = ""
    @State private var rate = ""
    @State private var saving = false
    @State private var scanning = false
    @State private var scanNote: String?
    @State private var photo: PhotosPickerItem?
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        let p = Fmt.parseAmount(price) ?? 0, r = Fmt.parseAmount(rate) ?? 0
        let pct = place.taxFreePct
        FormSheet(title: "تسجيل الشراء", saveTitle: "دفعت", saving: saving, onSave: save) {
            Section {
                Text(item.title).font(.ghHeadline)
                if item.costAmount == nil, let e = item.estimate {
                    Text("خطتك: " + ([item.planStore].compactMap { $0 } + ["\(e.fromList ? "سعر البوتيك" : "تقريباً") \(Fmt.money(e.amount, e.currency))"]).joined(separator: " · ") + " — أكّد السعر الفعلي")
                        .font(.ghSmall).foregroundStyle(GH.blue)
                }
            }
            Section {
                PhotosPicker(selection: $photo, matching: .images) {
                    HStack {
                        Label(scanning ? "نقرأ الإيصال…" : "اقرأ السعر من الإيصال", systemImage: "doc.text.viewfinder")
                        Spacer()
                        if scanning { ProgressView() }
                    }
                }
                .disabled(scanning)
            } footer: { Text(scanNote ?? "صوّر الإيصال ونعبي السعر والعملة عنك، وتنحفظ الصورة مع القطعة.") }
            Section("وين اشتريتها؟") {
                Picker("", selection: $place) { ForEach(PurchasePlace.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented)
                    .onChange(of: place) { _, np in
                        if np != .other { currency = np.currency; rate = rates.rateText(currency) }
                    }
            }
            Section {
                if place == .other || currency != place.currency {
                    Picker("العملة", selection: $currency) { ForEach(defaultRates.keys.sorted(), id: \.self) { Text($0) } }
                        .onChange(of: currency) { _, c in rate = rates.rateText(c) }
                }
                AmountRow(label: "سعر الشراء", text: $price, suffix: currency)
                AmountRow(label: "سعر الصرف", text: $rate, suffix: "ر.ع / \(currency)")
            } footer: { Text(rates.isLive ? "سعر الصرف من السوق اليوم، وتقدر تعدّله." : "سعر صرف تقريبي، عدّله إذا تبي.") }
            Section {
                LabeledContent("بالريال", value: Fmt.omr(p * r))
                LabeledContent(pct > 0 ? "تاكس فري المفروض (\(Int(pct))٪)" : "تاكس فري", value: pct > 0 ? Fmt.money(p * pct / 100, currency) : "ما في")
                    .foregroundStyle(pct > 0 ? GH.green : GH.secondary)
                LabeledContent("سعر البيع للعميل", value: Fmt.omr(item.price))
                if p > 0 && r > 0 { LabeledContent("ربحك التقديري", value: Fmt.omr(item.price - p * r)).foregroundStyle(GH.burgundy) }
            } footer: { Text("هذي البيانات لك بس، وما تطلع في الفاتورة. المبلغ ينخصم من رصيد العميل.") }
        }
        .onAppear(perform: setup)
        .onChange(of: photo) { _, it in if let it { Task { await scan(it) } } }
        .errorAlert($error)
    }

    private func setup() {
        guard !loaded else { return }
        loaded = true
        let i = item
        place = i.purchasePlace ?? i.planPlace ?? (i.listCurrency == "AED" ? .dubai : (i.listCurrency == "EUR" ? .boutiqueEu : PurchasePlace(rawValue: lastPlace) ?? .boutiqueEu))
        currency = i.costCurrency ?? i.estCurrency ?? place.currency
        let guess = i.costAmount ?? (i.estCurrency == currency ? i.estCost : nil) ?? (i.listCurrency == currency ? i.listPrice : nil)
        price = guess.map { String(format: "%.2f", $0) } ?? ""
        rate = i.costRate.map { "\($0)" } ?? rates.rateText(currency)
    }

    private func scan(_ it: PhotosPickerItem) async {
        guard let raw = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: raw),
              let data = img.resizedJPEG(maxSide: 1800, quality: 0.85) else { return }
        scanning = true
        scanNote = nil
        defer { scanning = false; photo = nil }
        Task { try? await store.uploadItemPhoto(item, kind: "receipt", data: data) }
        do {
            let res = J(try await Api.shared.upload("/ps/receipt-scan", field: "file", data: data))
            let total = res["total"].double
            let cur = res["currency"].string?.uppercased()
            if let total { price = String(format: "%.2f", total) }
            if let cur, defaultRates[cur] != nil, cur != currency {
                let match = PurchasePlace.allCases.first { $0 != .other && $0.currency == cur }
                if match != place { place = .other }
                currency = cur
                rate = rates.rateText(cur)
            }
            scanNote = "من الإيصال\(res["store"].string.map { " (\($0))" } ?? ""): \(total.map { String(format: "%.2f", $0) } ?? "—") \(cur ?? "") · راجعه قبل الحفظ"
        } catch { self.error = error.localizedDescription }
    }

    private func save() async {
        let p = Fmt.parseAmount(price) ?? 0, r = Fmt.parseAmount(rate) ?? 0
        guard p > 0 else { error = "اكتب سعر الشراء"; return }
        guard r > 0 else { error = "سعر الصرف غير صحيح"; return }
        saving = true
        do {
            try await store.recordPurchase(item, place: place, price: p, currency: currency, rate: r)
            lastPlace = place.rawValue
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Buying plan

struct PlanFormView: View {
    let item: OrderItem
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @Environment(\.dismiss) private var dismiss
    @State private var shop = ""
    @State private var place: PurchasePlace?
    @State private var currency = "EUR"
    @State private var cost = ""
    @State private var saving = false
    @State private var error: String?

    init(item: OrderItem) {
        self.item = item
        let p = item.planPlace ?? (item.listCurrency == "AED" ? .dubai : (item.listCurrency == "EUR" ? .boutiqueEu : nil))
        let c = item.estCurrency ?? item.listCurrency ?? p?.currency ?? "EUR"
        _shop = State(initialValue: item.planStore ?? "")
        _place = State(initialValue: p)
        _currency = State(initialValue: c)
        _cost = State(initialValue: (item.estCost ?? (item.listCurrency == c ? item.listPrice : nil)).map { String(format: "%.2f", $0) } ?? "")
    }

    private var knownStores: [String] {
        Array(Set(store.orders.flatMap { $0.items.compactMap(\.planStore) })).sorted()
    }

    var body: some View {
        let c = Fmt.parseAmount(cost) ?? 0
        let omr = c * rates.rate(currency)
        let tf = omr * (place?.taxFreePct ?? 0) / 100
        FormSheet(title: "وين وبكم", saving: saving, onSave: { await save() }) {
            Section { Text(item.title).font(.ghHeadline) }
            Section("وين بتشتريها؟") {
                FieldRow(label: "المحل", text: $shop, placeholder: "مثلاً: Dior Champs-Élysées")
                if !knownStores.isEmpty {
                    Menu("اختر من محلات خطتك") { ForEach(knownStores, id: \.self) { s in Button(s) { shop = s } } }
                }
                Picker("المكان", selection: $place) {
                    Text("—").tag(PurchasePlace?.none)
                    ForEach(PurchasePlace.allCases) { Text($0.label).tag(PurchasePlace?.some($0)) }
                }
                .onChange(of: place) { _, p in if let p, p != .other { currency = p.currency } }
            }
            Section("بكم تقريباً؟") {
                Picker("العملة", selection: $currency) { ForEach(defaultRates.keys.sorted(), id: \.self) { Text($0) } }
                AmountRow(label: "السعر التقريبي", text: $cost, suffix: currency)
                if c > 0 {
                    LabeledContent("بالريال", value: Fmt.omr(omr))
                    if tf > 0 { LabeledContent("تاكس فري متوقع", value: Fmt.omr(tf)).foregroundStyle(GH.green) }
                    LabeledContent("ربح تقريبي", value: Fmt.omr(item.price - omr + tf)).foregroundStyle(GH.burgundy)
                }
            }
            if item.hasPlan {
                Section { Button("مسح الخطة", role: .destructive) { Task { await save(clear: true) } } }
            }
        }
        .errorAlert($error)
    }

    private func save(clear: Bool = false) async {
        let c = Fmt.parseAmount(cost)
        saving = true
        do {
            try await store.savePlan(item, store: clear ? "" : shop.trimmingCharacters(in: .whitespaces), place: clear ? nil : place,
                                     cost: (clear || (c ?? 0) <= 0) ? nil : c, currency: currency, rate: rates.rate(currency))
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Payment

struct PaymentFormView: View {
    let order: Order
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var method = paymentMethods[0]
    @State private var date = Date()
    @State private var note = ""
    @State private var refund = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        FormSheet(title: refund ? "استرجاع مبلغ" : "دفعة جديدة", saving: saving, onSave: save) {
            Section {
                Picker("", selection: $refund) { Text("دفعة").tag(false); Text("استرجاع").tag(true) }.pickerStyle(.segmented)
                AmountRow(label: "المبلغ", text: $amount)
                Picker("الطريقة", selection: $method) { ForEach(paymentMethods, id: \.self) { Text($0) } }
                DatePicker("التاريخ", selection: $date, displayedComponents: .date)
                TextField("ملاحظة (اختياري)", text: $note)
            } footer: { Text("المتبقي على الطلب: \(Fmt.omr(order.remaining))") }
        }
        .onAppear { if amount.isEmpty && order.remaining > 0 { amount = numText(order.remaining, digits: 3) } }
        .errorAlert($error)
    }

    private func save() async {
        guard let v = Fmt.parseAmount(amount), v > 0 else { error = "اكتب المبلغ"; return }
        saving = true
        do {
            try await store.addPayment(order.id, amount: refund ? -v : v, method: method, paidOn: date, note: note.nilIfEmpty)
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

extension UIImage {
    /// JPEG no bigger than maxSide on its longest edge.
    func resizedJPEG(maxSide: CGFloat, quality: CGFloat) -> Data? {
        let s = max(size.width, size.height)
        guard s > maxSide else { return jpegData(compressionQuality: quality) }
        let k = maxSide / s
        let target = CGSize(width: size.width * k, height: size.height * k)
        let img = UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
        return img.jpegData(compressionQuality: quality)
    }
}
