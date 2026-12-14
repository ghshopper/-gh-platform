import SwiftUI
import Combine

/// Payment methods offered for the deposit (Dart `paymentMethods`).
fileprivate let orderPaymentMethods = ["تحويل بنكي", "نقداً", "رابط دفع", "أخرى"]

/// One piece being typed in the new-order form.
@MainActor
fileprivate final class OrderItemDraft: ObservableObject, Identifiable {
    let id = UUID()
    @Published var brand = ""
    @Published var name = ""
    @Published var details = ""
    /// Picked from the instant-delivery stock (the store product).
    @Published var productId: Int?
    let price = PriceDraft()
    /// The buying plan (from the assistant): where and roughly for how much.
    @Published var planPlace: PurchasePlace?
    @Published var planStore: String?
    @Published var estCost: Double?
    @Published var estCurrency: String?

    var hasPlan: Bool { planPlace != nil || planStore != nil || estCost != nil }

    var planText: String {
        var parts: [String] = []
        if let p = planPlace { parts.append(p.label) }
        if let s = planStore { parts.append(s) }
        if let c = estCost {
            let cur = estCurrency ?? "EUR"
            let sym = cur == "EUR" ? "€" : cur == "AED" ? "د.إ" : cur
            parts.append(c == c.rounded() ? "\(Int(c)) \(sym)" : String(format: "%.2f %@", c, sym))
        }
        return parts.joined(separator: " · ")
    }
}

/// The pieces of the form; re-renders when any piece's price changes (for the totals).
@MainActor
fileprivate final class OrderItemsDraft: ObservableObject {
    @Published var items: [OrderItemDraft] = []
    private var subs: [UUID: AnyCancellable] = [:]

    init() { add() }

    func add() {
        let d = OrderItemDraft()
        subs[d.id] = d.price.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        items.append(d)
    }

    /// A piece from the instant stock: fills the first empty piece, or adds one.
    func addInstant(_ p: InstantPiece) {
        let empty = items.first { $0.productId == nil && $0.name.trimmingCharacters(in: .whitespaces).isEmpty && $0.brand.trimmingCharacters(in: .whitespaces).isEmpty }
        if empty == nil { add() }
        guard let d = empty ?? items.last else { return }
        d.brand = p.brand
        d.name = p.name
        d.productId = p.id
        d.price.omrText = String(format: "%.3f", p.price)
        objectWillChange.send()
    }

    /// Pieces already taken from each instant product.
    var takenInstant: [Int: Int] {
        var m: [Int: Int] = [:]
        for d in items { if let id = d.productId { m[id, default: 0] += 1 } }
        return m
    }

    /// Pieces from the assistant: replace the empty ones, keep what was typed.
    func apply(_ pieces: [AssistantDraft.Piece]) {
        for d in items where d.productId == nil && d.name.trimmingCharacters(in: .whitespaces).isEmpty
            && d.brand.trimmingCharacters(in: .whitespaces).isEmpty { remove(d) }
        for p in pieces {
            add()
            guard let d = items.last else { continue }
            d.brand = p.brand ?? ""
            d.name = p.name
            d.details = p.details ?? ""
            if let v = p.sellPrice {
                if p.sellCurrency == "OMR" {
                    d.price.currency = "OMR"
                    d.price.omrText = v == v.rounded() ? String(Int(v)) : String(format: "%.3f", v)
                } else {
                    d.price.currency = p.sellCurrency
                    d.price.foreign = v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v)
                    d.price.recompute()
                }
            }
            d.planPlace = p.planPlace
            d.planStore = p.planStore
            d.estCost = p.estCost
            d.estCurrency = p.estCurrency
        }
        if items.isEmpty { add() }
        objectWillChange.send()
    }

    func remove(_ d: OrderItemDraft) {
        subs[d.id] = nil
        items.removeAll { $0.id == d.id }
    }

    var itemsTotal: Double { items.reduce(0) { $0 + $1.price.omrValue } }
}

/// Picks a trip (Dart `pickTrip` from trips_page.dart). Returns the trip id, "" for no trip, nil when cancelled.
@MainActor
fileprivate func orderFormPickTrip(current: String?) async -> String? {
    await pickTrip(current: current)
}

/// The fields of one piece (inside its GHSection).
fileprivate struct OrderItemRows: View {
    @ObservedObject var item: OrderItemDraft

    var body: some View {
        BrandField(text: $item.brand, placeholder: "Cartier")
        FieldRow("القطعة", text: $item.name, placeholder: "Love Bracelet")
        FieldRow("التفاصيل", text: $item.details, placeholder: "المقاس، اللون…")
        PriceRows(draft: item.price)
        if item.hasPlan {
            HStack(spacing: 8) {
                IconBox("cart", color: GH.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("خطة الشراء").font(.gh(12)).foregroundStyle(GH.secondary)
                    Text(item.planText).font(.gh(15)).foregroundStyle(GH.label)
                }
                Spacer()
                Button {
                    item.planPlace = nil; item.planStore = nil; item.estCost = nil; item.estCurrency = nil
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(GH.tertiary) }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

/// New order. Gives back the new order id.
struct OrderFormPage: View {
    var customer: Customer?
    var tripId: String?
    var assistant = false
    var done: ((String?) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @StateObject private var draft = OrderItemsDraft()

    @State private var chosenCustomer: Customer?
    @State private var chosenTrip: String?
    @State private var delivery = ""
    @State private var deposit = ""
    @State private var notes = ""
    @State private var method = "تحويل بنكي"
    @State private var deliveryMethod: DeliveryMethod = .home
    @State private var saving = false
    @State private var started = false
    @State private var instantPicker = false
    @State private var clientName = ""
    @State private var showAssistant = false
    @State private var aiSummary: String?
    @State private var aiMissing: [String] = []
    /// A customer the assistant heard who isn't saved yet: created on save.
    @State private var newCustomer: (name: String, phone: String?)?

    init(customer: Customer? = nil, tripId: String? = nil, assistant: Bool = false, done: ((String?) -> Void)? = nil) {
        self.customer = customer
        self.tripId = tripId
        self.assistant = assistant
        self.done = done
        _chosenCustomer = State(initialValue: customer)
        _chosenTrip = State(initialValue: tripId)
    }

    var body: some View {
        GHPage("طلب جديد",
               trailing: { saveButton },
               leading: { NavButton("إلغاء") { cancel() } }) {
            assistantSection
            pickersSection
            itemSections
            addItemButton
            deliverySection
            notesSection
            totalsSection
        }
        .onAppear { start() }
        .sheet(isPresented: $instantPicker) {
            InstantPickerSheet(taken: draft.takenInstant) { p in draft.addInstant(p) }
        }
        .sheet(isPresented: $showAssistant) {
            AssistantSheet { d in apply(d) }
        }
    }

    // MARK: parts

    @ViewBuilder
    private var saveButton: some View {
        if saving {
            ProgressView()
        } else {
            NavButton("حفظ", bold: true) { save() }
        }
    }

    @ViewBuilder
    private var assistantSection: some View {
        if let aiSummary {
            GHSection("فهمت", footer: "راجع الطلب قبل الحفظ.") {
                Text(aiSummary).font(.gh(15)).foregroundStyle(GH.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                ForEach(aiMissing, id: \.self) { m in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(GH.amber).font(.system(size: 14))
                        Text(m).font(.gh(14)).foregroundStyle(GH.secondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 10)
                }
            }
        } else {
            Pad(top: 4) {
                SecondaryButton("اكتب أو قول الطلب للمساعد", icon: "sparkles") { showAssistant = true }
            }
        }
    }

    private var customerLabel: String? {
        if let c = chosenCustomer { return c.name }
        if let n = newCustomer { return "جديد: \(n.name)" }
        return nil
    }

    private var pickersSection: some View {
        GHSection {
            PickerRow("العميل", value: customerLabel, placeholder: "اختر") { pickCustomer() }
            PickerRow("الرحلة", value: store.trip(chosenTrip)?.name, placeholder: "بدون رحلة") { pickTrip() }
            if chosenCustomer?.isPartner == true {
                FieldRow("عميل الشريك", text: $clientName, placeholder: "اسم عميلها (اختياري)")
            }
        }
    }

    private var itemSections: some View {
        ForEach(Array(draft.items.enumerated()), id: \.element.id) { k, d in
            itemSection(k, d)
        }
    }

    private func itemSection(_ k: Int, _ d: OrderItemDraft) -> some View {
        let canRemove = draft.items.count > 1
        return GHSection(d.productId != nil ? "القطعة \(k + 1) · تسليم فوري ⚡" : "القطعة \(k + 1)", trailing: {
            if canRemove {
                HeaderButton("حذف") { draft.remove(d) }
            }
        }) {
            OrderItemRows(item: d)
        }
    }

    private var addItemButton: some View {
        Pad(top: 12) {
            VStack(spacing: 10) {
                SecondaryButton("من التسليم الفوري", icon: "bolt.fill") { instantPicker = true }
                SecondaryButton("إضافة قطعة", icon: "plus") { draft.add() }
            }
        }
    }

    private var deliveryFooter: String {
        if deliveryMethod.isCourier {
            return "رابط تتبّع \(deliveryMethod.carrierName) تضيفه من الطلب بعدين. الأسعار تتغيّر من بيانات الشركة."
        }
        return "مندوبنا يوصل لباب البيت. الأسعار تتغيّر من بيانات الشركة."
    }

    private var deliverySection: some View {
        GHSection("التوصيل والعربون", footer: deliveryFooter) {
            DeliveryPicker(value: deliveryMethod, onChanged: { m in chooseDelivery(m) })
            AmountRow("رسوم التوصيل", text: $delivery)
            AmountRow("العربون", text: $deposit)
            PickerRow("طريقة الدفع", value: method) { pickMethod() }
        }
    }

    private var notesSection: some View {
        GHSection("ملاحظات") {
            NotesRow(text: $notes, placeholder: "اختياري")
        }
    }

    private var deliveryValue: Double { parseAmount(delivery) ?? 0 }

    private var totalsSection: some View {
        let itemsTotal = draft.itemsTotal
        let fee = deliveryValue
        return GHSection {
            KV("مجموع القطع", omr(itemsTotal))
            KV("التوصيل", omr(fee))
            KV("الإجمالي", omr(itemsTotal + fee), strong: true, color: GH.burgundy)
        }
    }

    // MARK: logic

    private func start() {
        guard !started else { return }
        started = true
        delivery = feeText(store.settings.deliveryHomeFee)
        if tripId == nil { chosenTrip = store.trips.first?.id }
        if assistant { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showAssistant = true } }
    }

    private func feeText(_ v: Double) -> String {
        v == v.rounded() ? String(format: "%.0f", v) : "\(v)"
    }

    private func chooseDelivery(_ m: DeliveryMethod) {
        deliveryMethod = m
        delivery = feeText(store.settings.feeFor(m))
    }

    private func pickCustomer() {
        Task { @MainActor in
            let c: Customer? = await Nav.shared.pushForResult { done in CustomerPickerPage(done: done) }
            if let c { chosenCustomer = c; newCustomer = nil }
        }
    }

    /// Fills the form from the assistant's draft (nothing is saved yet).
    private func apply(_ d: AssistantDraft) {
        aiSummary = d.summary ?? "عبّيت الطلب"
        aiMissing = d.missing
        if !d.items.isEmpty { draft.apply(d.items) }
        if let t = d.tripId { chosenTrip = t }
        if let m = d.deliveryMethod { chooseDelivery(m) }
        if let v = d.deposit { deposit = feeText(v) }
        if let m = d.depositMethod { method = m }
        if let n = d.notes, !n.isEmpty { notes = notes.isEmpty ? n : notes + "\n" + n }
        if chosenCustomer != nil && customer != nil { return }   // opened from a customer's page
        if let m = d.match {
            chosenCustomer = store.customer(m.id) ?? store.customers.first { $0.id == m.id }
            if chosenCustomer != nil { newCustomer = nil; return }
        }
        let heard = d.customerName.map { (name: $0, phone: d.customerPhone) }
        if d.candidates.isEmpty {
            if let heard { newCustomer = heard; chosenCustomer = nil }
            return
        }
        Task { @MainActor in
            var actions = d.candidates.map { p in
                SheetAction(p.phone.map { "\(p.name) · \(prettyPhone($0) ?? $0)" } ?? p.name, p.id)
            }
            if let heard { actions.append(SheetAction("عميل جديد: \(heard.name)", "__new")) }
            let pick: String? = await pickAction(title: "أي عميل؟", actions: actions)
            if pick == "__new" { newCustomer = heard; chosenCustomer = nil }
            else if let pick, let c = store.customer(pick) { chosenCustomer = c; newCustomer = nil }
            else if let heard { newCustomer = heard }
        }
    }

    private func pickTrip() {
        let current = chosenTrip
        Task { @MainActor in
            if let id = await orderFormPickTrip(current: current) {
                chosenTrip = id.isEmpty ? nil : id
            }
        }
    }

    private func pickMethod() {
        Task { @MainActor in
            let actions = orderPaymentMethods.map { SheetAction($0, $0) }
            let m: String? = await pickAction(title: "طريقة الدفع", actions: actions)
            if let m { method = m }
        }
    }

    private func cancel() {
        if let done { done(nil) } else { dismiss() }
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func itemsJSON() -> [JSON] {
        var out: [JSON] = []
        for d in draft.items {
            let name = trimmed(d.name)
            if name.isEmpty { continue }
            let brand = trimmed(d.brand)
            let details = trimmed(d.details)
            var m: JSON = [
                "name": name,
                "brand": nn(brand.isEmpty ? nil : brand),
                "details": nn(details.isEmpty ? nil : details),
            ]
            for (k, v) in d.price.fields { m[k] = v }
            if let pid = d.productId { m["product_id"] = pid }
            if d.productId == nil {
                if let p = d.planPlace { m["plan_place"] = p.key }
                if let s = d.planStore { m["plan_store"] = s }
                if let c = d.estCost { m["est_cost"] = c; m["est_currency"] = d.estCurrency ?? "EUR" }
            }
            out.append(m)
        }
        return out
    }

    private func save() {
        if chosenCustomer == nil, newCustomer != nil, itemsJSON().isEmpty {
            toast("أضف قطعة وحدة على الأقل", error: true)
            return
        }
        if chosenCustomer == nil, let n = newCustomer {
            saving = true
            Task { @MainActor in
                do {
                    chosenCustomer = try await Store.shared.saveCustomer(name: n.name, phone: n.phone, city: nil, address: nil, notes: nil)
                    newCustomer = nil
                    saving = false
                    save()
                } catch {
                    saving = false
                    toastError(error)
                }
            }
            return
        }
        guard let c = chosenCustomer else {
            toast("اختر العميل أول", error: true)
            return
        }
        let items = itemsJSON()
        if items.isEmpty {
            toast("أضف قطعة وحدة على الأقل", error: true)
            return
        }
        saving = true
        let trip = chosenTrip
        let fee = parseAmount(delivery) ?? 0
        let methodKey = deliveryMethod.key
        let n = trimmed(notes)
        let dep = parseAmount(deposit) ?? 0
        let depMethod = method
        let drafts = draft.items
        let client = c.isPartner ? trimmed(clientName) : ""
        Task { @MainActor in
            do {
                let id = try await Store.shared.createOrder(
                    customerId: c.id, tripId: trip, deliveryFee: fee, deliveryMethod: methodKey,
                    notes: n.isEmpty ? nil : n, items: items, deposit: dep, depositMethod: depMethod,
                    clientName: client.isEmpty ? nil : client)
                for d in drafts { d.price.remember() }
                if let done {
                    done(id)
                } else {
                    dismiss()
                    pushPage(OrderDetailPage(orderId: id))
                }
            } catch {
                saving = false
                toastError(error)
            }
        }
    }
}
