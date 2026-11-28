import SwiftUI

struct PurchasesView: View {
    var body: some View {
        MasterDetail(emptyIcon: "receipt", emptyText: "اختر فاتورة شراء") { PurchasesList() }
    }
}

struct PurchasesList: View {
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        let total = store.invoices.reduce(0) { $0 + $1.totalOmr }
        ScrollView {
            VStack(spacing: 16) {
                if store.invoices.isEmpty {
                    EmptyState(icon: "bag", title: "ما في فواتير شراء", message: "سجّل فاتورة المحل إذا اشتريت أكثر من قطعة مرة وحدة، واربط فيها القطع.")
                } else {
                    Section_(header: nil) { KV("مجموع المشتريات", Fmt.omr(total), strong: true) }
                    Section_(header: nil) {
                        ForEach(Array(store.invoices.enumerated()), id: \.element.id) { i, inv in
                            if i > 0 { RowDivider(inset: 60) }
                            let count = store.allItems.filter { $0.item.purchaseInvoiceId == inv.id }.count
                            RouteRow(route: .invoice(inv.id)) {
                                Tile(inv.store, subtitle: ([Fmt.date(inv.purchasedOn)] + [inv.country].compactMap { $0 } + ["\(count) قطعة"]).joined(separator: " · "),
                                     value: Fmt.money(inv.totalAmount, inv.currency), valueColor: GH.secondary) { IconBox(icon: "bag.fill", color: GH.gold) }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("فواتير الشراء")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus.circle.fill") } } }
        .sheet(isPresented: $adding) { NavigationStack { PurchaseInvoiceView(invoiceId: nil, asSheet: true) } }
    }
}

/// Add or edit a shop invoice and link pieces to it.
struct PurchaseInvoiceView: View {
    let invoiceId: String?
    var asSheet = false
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @Environment(\.dismiss) private var dismiss
    @State private var shop = ""
    @State private var number = ""
    @State private var country = ""
    @State private var total = ""
    @State private var currency = "EUR"
    @State private var rate = ""
    @State private var date = Date()
    @State private var picked: [OrderItem] = []
    @State private var costs: [String: String] = [:]
    @State private var choosing = false
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false
    @State private var askDelete = false
    @State private var unlink: OrderItem?

    private var inv: PurchaseInvoice? { store.invoices.first { $0.id == invoiceId } }

    var body: some View {
        let linked = inv == nil ? [] : store.allItems.filter { $0.item.purchaseInvoiceId == inv!.id }
        Form {
            Section {
                FieldRow(label: "المحل", text: $shop, placeholder: "Cartier Paris")
                FieldRow(label: "رقم الفاتورة", text: $number)
                FieldRow(label: "البلد", text: $country, placeholder: "فرنسا")
                DatePicker("التاريخ", selection: $date, displayedComponents: .date)
            }
            Section {
                Picker("العملة", selection: $currency) { ForEach(defaultRates.keys.sorted(), id: \.self) { Text($0) } }
                    .onChange(of: currency) { _, c in if loaded { rate = rates.rateText(c) } }
                AmountRow(label: "سعر الصرف", text: $rate, suffix: "ر.ع / \(currency)")
                AmountRow(label: "المجموع", text: $total, suffix: currency)
            }
            if !linked.isEmpty {
                Section("القطع المربوطة") {
                    ForEach(linked, id: \.item.id) { e in
                        Button { unlink = e.item } label: {
                            HStack {
                                VStack(alignment: .leading) { Text(e.item.title).foregroundStyle(GH.label); Text(store.customerName(e.order)).font(.ghSmall).foregroundStyle(GH.secondary) }
                                Spacer()
                                if let c = e.item.costAmount { Text(Fmt.money(c, e.item.costCurrency ?? currency)).font(.ghMoney).foregroundStyle(GH.secondary) }
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(picked) { i in
                    AmountRow(label: i.name, text: Binding(get: { costs[i.id] ?? "" }, set: { costs[i.id] = $0 }), suffix: currency)
                }
                Button { choosing = true } label: { Label("اختيار قطع", systemImage: "link") }
            } header: { Text("ربط قطع بهذي الفاتورة") } footer: { Text("القطع اللي بانتظار الشراء تتحول تلقائياً إلى «تم الشراء».") }
            if inv != nil {
                Section { Button("حذف الفاتورة", role: .destructive) { askDelete = true } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle(inv?.store ?? "فاتورة شراء")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if asSheet { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else { Button("حفظ") { Task { await save() } }.bold() }
            }
        }
        .onAppear(perform: setup)
        .sheet(isPresented: $choosing) {
            ItemMultiPicker(options: store.allItems.filter { $0.item.purchaseInvoiceId == nil && !picked.map(\.id).contains($0.item.id) }) { chosen in
                for i in chosen {
                    picked.append(i)
                    costs[i.id] = i.costAmount.map { String(format: "%.2f", $0) } ?? ""
                }
            }
        }
        .confirmationDialog("حذف الفاتورة؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) { Task { if let i = inv { try? await store.deletePurchaseInvoice(i.id) }; dismiss() } }
        } message: { Text("القطع تبقى في طلباتها.") }
        .confirmationDialog("فك ربط \(unlink?.name ?? "")؟", isPresented: Binding(get: { unlink != nil }, set: { if !$0 { unlink = nil } }), titleVisibility: .visible) {
            Button("فك الربط", role: .destructive) { if let u = unlink { Task { try? await store.unlinkItem(u.id) } } }
        }
        .errorAlert($error)
    }

    private func setup() {
        guard !loaded else { return }
        if let i = inv {
            shop = i.store; number = i.invoiceNo ?? ""; country = i.country ?? ""
            total = String(format: "%.2f", i.totalAmount); currency = i.currency; rate = "\(i.rate)"; date = i.purchasedOn ?? Date()
        } else {
            rate = rates.rateText(currency)
        }
        DispatchQueue.main.async { loaded = true }
    }

    private func save() async {
        let r = Fmt.parseAmount(rate) ?? 0
        guard let s = shop.nilIfEmpty, r > 0 else { error = "اكتب اسم المحل وسعر الصرف"; return }
        let link = picked.map { ($0, Fmt.parseAmount(costs[$0.id] ?? "") ?? 0) }
        var t = Fmt.parseAmount(total) ?? 0
        if t == 0 { t = link.reduce(0) { $0 + $1.1 } }
        saving = true
        do {
            try await store.savePurchaseInvoice(id: inv?.id, store: s, invoiceNo: number.nilIfEmpty, purchasedOn: date, country: country.nilIfEmpty,
                                                currency: currency, rate: r, totalAmount: t, notes: nil, link: link)
            saving = false
            picked = []
            if asSheet || inv == nil { dismiss() }
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

/// Choose several pieces (with their order) from a list.
struct ItemMultiPicker: View {
    let options: [(order: Order, item: OrderItem)]
    let onPick: ([OrderItem]) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sel: Set<String> = []

    var body: some View {
        NavigationStack {
            List(options, id: \.item.id) { e in
                let on = sel.contains(e.item.id)
                Button { if on { sel.remove(e.item.id) } else { sel.insert(e.item.id) } } label: {
                    HStack {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? GH.burgundy : GH.tertiary)
                        VStack(alignment: .leading) {
                            Text(e.item.title).foregroundStyle(GH.label)
                            Text("\(store.customerName(e.order)) · \(e.item.status.label)").font(.ghSmall).foregroundStyle(GH.secondary)
                        }
                        Spacer()
                        Text(Fmt.omr(e.item.price)).font(.ghMoney).foregroundStyle(GH.secondary)
                    }
                }
            }
            .overlay { if options.isEmpty { EmptyState(icon: "link", title: "كل القطع مربوطة بفواتير") } }
            .navigationTitle("اختر القطع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("إضافة (\(sel.count))") { onPick(options.map(\.item).filter { sel.contains($0.id) }); dismiss() }.disabled(sel.isEmpty)
                }
            }
        }
    }
}
