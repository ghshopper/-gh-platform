import SwiftUI

@MainActor
struct TripStats {
    let orders: [Order]
    let expenses: [TripExpense]
    let sales: Double, cost: Double, spent: Double
    let toBuy: Int
    var profit: Double { sales - cost - spent }

    init(_ t: Trip, _ store: Store) {
        orders = store.ordersOf(trip: t.id)
        expenses = store.expensesOf(trip: t.id)
        sales = orders.reduce(0) { $0 + $1.netSales }
        cost = orders.reduce(0) { $0 + $1.costOmr }
        spent = expenses.reduce(0) { $0 + $1.omr }
        toBuy = orders.flatMap(\.activeItems).filter { $0.status == .requested }.count
    }
}

struct TripsView: View {
    var body: some View {
        MasterDetail(emptyIcon: "airplane", emptyText: "اختر رحلة من القائمة") { TripsList() }
    }
}

struct TripsList: View {
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @State private var adding = false

    var body: some View {
        ScrollView {
            Group {
                if !store.ready {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else if store.trips.isEmpty {
                    EmptyState(icon: "airplane", title: "ما في رحلات",
                               message: "سوّ رحلة (مثلاً «ميلان أكتوبر») واربط فيها الطلبات، وبتطلع لك قائمة تسوّق مرتبة حسب المحل وحساب ربح الرحلة.")
                } else {
                    Section_(header: nil) {
                        ForEach(Array(store.trips.enumerated()), id: \.element.id) { i, t in
                            if i > 0 { RowDivider(inset: 60) }
                            let s = TripStats(t, store)
                            RouteRow(route: .trip(t.id)) {
                                Tile(t.name, subtitle: ([t.startsOn.map { Fmt.date($0) }].compactMap { $0 } + ["\(s.orders.count) طلب"]
                                                        + (s.toBuy > 0 ? ["\(s.toBuy) قطعة للشراء"] : [])).joined(separator: " · ")) {
                                    IconBox(icon: "airplane", color: GH.gold)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("الرحلات")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus.circle.fill") } } }
        .sheet(isPresented: $adding) { TripFormView { open(.trip($0)) } }
    }
}

struct TripDetailView: View {
    let tripId: String
    enum Tab: String, CaseIterable { case shopping = "قائمة التسوّق", orders = "الطلبات", expenses = "المصاريف" }
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @Environment(\.openRoute) private var open
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    @State private var tab: Tab = .shopping
    @State private var editing = false
    @State private var askDelete = false
    @State private var newOrder = false
    @State private var addExpense = false
    @State private var buying: OrderItem?
    @State private var planning: OrderItem?
    @State private var deleteExpense: TripExpense?

    var body: some View {
        if let t = store.trip(tripId) { content(t) } else { EmptyState(icon: "airplane", title: "غير موجودة").ghPage() }
    }

    private func content(_ t: Trip) -> some View {
        let s = TripStats(t, store)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: size == .regular ? 4 : 2)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: cols, spacing: 10) {
                    StatCard(icon: "chart.bar.fill", label: "المبيعات", value: Fmt.omr(s.sales), hero: true)
                    StatCard(icon: "bag.fill", color: GH.amber, label: "المشتريات", value: Fmt.omr(s.cost))
                    StatCard(icon: "airplane", color: GH.blue, label: "مصاريف الرحلة", value: Fmt.omr(s.spent))
                    StatCard(icon: "sum", color: s.profit < 0 ? GH.red : GH.green, label: "صافي الربح", value: Fmt.omr(s.profit))
                }
                Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                switch tab {
                case .shopping: shopping(s)
                case .orders: ordersTab(s)
                case .expenses: expensesTab(t, s)
                }
            }
            .padding(16)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "طلب جديد في الرحلة", icon: "plus") { newOrder = true }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity).background(.bar)
        }
        .navigationTitle(t.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("تعديل الرحلة") { editing = true }
                    Button("حذف الرحلة", role: .destructive) { askDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $editing) { TripFormView(trip: t) }
        .sheet(isPresented: $newOrder) { OrderFormView(tripId: t.id) { open(.order($0)) } }
        .sheet(isPresented: $addExpense) { ExpenseFormView(tripId: t.id) }
        .sheet(item: $buying) { PurchaseFormView(item: $0) }
        .sheet(item: $planning) { PlanFormView(item: $0) }
        .confirmationDialog("حذف \(t.name)؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { Task { try? await store.deleteTrip(t.id); dismiss() } }
        } message: { Text("الطلبات تبقى، بس تنفك من الرحلة.") }
        .confirmationDialog("حذف \(deleteExpense?.title ?? "")؟", isPresented: Binding(get: { deleteExpense != nil }, set: { if !$0 { deleteExpense = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) { if let e = deleteExpense { Task { try? await store.deleteExpense(e.id) } } }
        }
    }

    private func estOmr(_ i: OrderItem) -> Double {
        guard let e = i.estimate else { return 0 }
        return e.amount * ((!e.fromList ? i.estRate : nil) ?? rates.rate(e.currency))
    }
    private func tfOmr(_ i: OrderItem) -> Double { estOmr(i) * (i.planPlace?.taxFreePct ?? 0) / 100 }

    @ViewBuilder
    private func shopping(_ s: TripStats) -> some View {
        // one stop per shop from the plan; pieces without a shop stay by brand
        var groups: [String: [(Order, OrderItem)]] = [:]
        let _ = s.orders.forEach { o in
            o.activeItems.filter { $0.status == .requested }.forEach { i in
                let key = i.planStore?.nilIfEmpty ?? "\((i.brand ?? "بدون براند").trimmingCharacters(in: .whitespaces)) · بدون محل"
                groups[key, default: []].append((o, i))
            }
        }
        if groups.isEmpty {
            EmptyState(icon: "checkmark.seal", title: "ما في شي باقي تشتريه", message: "كل القطع في هذي الرحلة انشرت 👌")
        } else {
            let all = groups.values.flatMap { $0.map(\.1) }
            let priced = all.filter { $0.estimate != nil }
            let byCur = Dictionary(grouping: priced, by: { $0.estimate!.currency }).mapValues { $0.reduce(0) { $0 + $1.estimate!.amount } }
            let total = priced.reduce(0) { $0 + estOmr($1) }
            let tf = priced.reduce(0) { $0 + tfOmr($1) }
            let sales = priced.reduce(0) { $0 + $1.price }
            let missing = all.count - priced.count
            let keys = groups.keys.sorted { a, b in
                let na = a.hasSuffix("بدون محل"), nb = b.hasSuffix("بدون محل")
                return na != nb ? !na : a < b
            }
            Section_(header: "تقريباً بتدفع",
                     footer: missing > 0 ? "\(missing) قطعة بدون سعر تقريبي (ما داخلة في المجموع). اضغط عليها وحط وين وبكم." : "تقريبي بسعر صرف اليوم. السعر الفعلي يتأكد وقت الشراء.") {
                KV("المجموع", Fmt.omr(total), strong: true)
                if byCur.count > 1 || (byCur.count == 1 && byCur.keys.first != "OMR") {
                    KV("بالعملات", byCur.sorted { $0.key < $1.key }.map { Fmt.money($0.value, $0.key) }.joined(separator: " + "), color: GH.secondary)
                }
                KV("تاكس فري متوقع", "− \(Fmt.omr(tf))", color: GH.green)
                KV("الصافي", Fmt.omr(total - tf), strong: true)
                KV("بيعها للعملاء", Fmt.omr(sales), color: GH.secondary)
                KV("ربح تقريبي", Fmt.omr(sales - (total - tf)), color: GH.burgundy)
            }
            let cols = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: size == .regular ? 2 : 1)
            LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
                ForEach(keys, id: \.self) { k in
                    let entries = groups[k]!
                    let sub = entries.reduce(0) { $0 + estOmr($1.1) }
                    Section_(header: "\(k) · \(entries.count)" + (sub > 0 ? " · ≈ \(Fmt.omr(sub))" : "")) {
                        ForEach(Array(entries.enumerated()), id: \.element.1.id) { idx, e in
                            if idx > 0 { RowDivider() }
                            shopRow(e.0, e.1)
                        }
                    }
                }
            }
        }
    }

    private func shopRow(_ o: Order, _ i: OrderItem) -> some View {
        let est = i.estimate
        return Menu {
            Button("اشتريتها (أكّد السعر)") { buying = i }
            Button(i.hasPlan ? "تعديل وين وبكم" : "وين وبكم تقريباً") { planning = i }
        } label: {
            Tile(i.planStore == nil ? i.name : i.title,
                 subtitle: ([store.customerName(o)] + [i.details].compactMap { $0 } + ["للعميل \(Fmt.omr(i.price))"]).joined(separator: " · "),
                 value: est.map { Fmt.money($0.amount, $0.currency) } ?? "بدون سعر") {
                if let p = i.photoPath { Thumb(path: p, size: 40) }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func ordersTab(_ s: TripStats) -> some View {
        if s.orders.isEmpty {
            EmptyState(icon: "doc.text", title: "ما في طلبات في الرحلة")
        } else {
            Section_(header: "\(s.orders.count) طلب") {
                ForEach(Array(s.orders.enumerated()), id: \.element.id) { i, o in
                    if i > 0 { RowDivider() }
                    Button { open(.order(o.id)) } label: { OrderRow(order: o) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func expensesTab(_ t: Trip, _ s: TripStats) -> some View {
        Section_(header: "المصاريف", trailing: AnyView(Button { addExpense = true } label: { Label("إضافة مصروف", systemImage: "plus").font(.ghSmall) })) {
            if s.expenses.isEmpty { Tile("ما في مصاريف", subtitle: "الطيران، الفندق، المواصلات…", showChevron: false) }
            ForEach(Array(s.expenses.enumerated()), id: \.element.id) { i, e in
                if i > 0 { RowDivider() }
                Tile(e.title, subtitle: ([Fmt.date(e.spentOn)] + (e.currency != "OMR" ? [Fmt.money(e.amount, e.currency)] : [])).joined(separator: " · "),
                     value: Fmt.omr(e.omr), showChevron: false)
                    .contextMenu { Button("حذف", role: .destructive) { deleteExpense = e } }
                    .onLongPressGesture { deleteExpense = e }
            }
        }
    }
}

// MARK: - Forms

struct TripFormView: View {
    var trip: Trip?
    var onSaved: (String) -> Void = { _ in }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var dest = ""
    @State private var notes = ""
    @State private var hasDates = false
    @State private var from = Date()
    @State private var to = Date()
    @State private var saving = false
    @State private var error: String?

    init(trip: Trip? = nil, onSaved: @escaping (String) -> Void = { _ in }) {
        self.trip = trip
        self.onSaved = onSaved
        _name = State(initialValue: trip?.name ?? "")
        _dest = State(initialValue: trip?.destination ?? "")
        _notes = State(initialValue: trip?.notes ?? "")
        _hasDates = State(initialValue: trip?.startsOn != nil)
        _from = State(initialValue: trip?.startsOn ?? Date())
        _to = State(initialValue: trip?.endsOn ?? trip?.startsOn ?? Date())
    }

    var body: some View {
        FormSheet(title: trip == nil ? "رحلة جديدة" : "تعديل الرحلة", saving: saving, onSave: save) {
            Section {
                FieldRow(label: "الاسم", text: $name, placeholder: "ميلان أكتوبر")
                FieldRow(label: "الوجهة", text: $dest, placeholder: "ميلان، باريس…")
            }
            Section {
                Toggle("التواريخ", isOn: $hasDates)
                if hasDates {
                    DatePicker("من", selection: $from, displayedComponents: .date)
                    DatePicker("إلى", selection: $to, in: from..., displayedComponents: .date)
                }
            }
            Section("ملاحظات") { TextField("اختياري", text: $notes, axis: .vertical) }
        }
        .errorAlert($error)
    }

    private func save() async {
        guard let n = name.nilIfEmpty else { error = "اكتب اسم الرحلة"; return }
        saving = true
        do {
            let id = try await store.saveTrip(id: trip?.id, name: n, destination: dest.nilIfEmpty, startsOn: hasDates ? from : nil,
                                              endsOn: hasDates ? to : nil, notes: notes.nilIfEmpty)
            dismiss()
            onSaved(id)
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

struct ExpenseFormView: View {
    var tripId: String?
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var amount = ""
    @State private var currency = "OMR"
    @State private var rate = "1"
    @State private var date = Date()
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        FormSheet(title: "مصروف جديد", saving: saving, onSave: save) {
            Section {
                FieldRow(label: "المصروف", text: $title, placeholder: "طيران، فندق…")
                Picker("العملة", selection: $currency) { ForEach(defaultRates.keys.sorted(), id: \.self) { Text($0) } }
                    .onChange(of: currency) { _, c in rate = c == "OMR" ? "1" : rates.rateText(c) }
                AmountRow(label: "المبلغ", text: $amount, suffix: currency)
                if currency != "OMR" { AmountRow(label: "سعر الصرف", text: $rate, suffix: "ر.ع / \(currency)") }
                DatePicker("التاريخ", selection: $date, displayedComponents: .date)
            }
            if currency != "OMR", let a = Fmt.parseAmount(amount), let r = Fmt.parseAmount(rate) {
                Section { LabeledContent("بالريال", value: Fmt.omr(a * r)) }
            }
        }
        .errorAlert($error)
    }

    private func save() async {
        guard let t = title.nilIfEmpty else { error = "اكتب المصروف"; return }
        guard let a = Fmt.parseAmount(amount), a > 0 else { error = "اكتب المبلغ"; return }
        saving = true
        do {
            try await store.addExpense(tripId: tripId, title: t, amount: a, currency: currency, rate: Fmt.parseAmount(rate) ?? 1, spentOn: date)
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}
