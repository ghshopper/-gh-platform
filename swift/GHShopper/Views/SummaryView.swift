import SwiftUI

struct SummaryView: View {
    enum Period: String, CaseIterable { case month = "هذا الشهر", lastMonth = "الماضي", year = "السنة", all = "الكل" }
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @Environment(\.horizontalSizeClass) private var size
    @State private var period: Period = .month
    @State private var addExpense = false

    private func inPeriod(_ d: Date?) -> Bool {
        guard let d else { return period == .all }
        let cal = Calendar.current, now = Date()
        switch period {
        case .month: return cal.isDate(d, equalTo: now, toGranularity: .month)
        case .lastMonth: return cal.isDate(d, equalTo: cal.date(byAdding: .month, value: -1, to: now)!, toGranularity: .month)
        case .year: return cal.isDate(d, equalTo: now, toGranularity: .year)
        case .all: return true
        }
    }

    var body: some View {
        let orders = store.orders.filter { inPeriod($0.createdAt) }
        let items = orders.flatMap(\.activeItems)
        let sales = orders.reduce(0) { $0 + $1.itemsTotal }
        let delivery = orders.reduce(0) { $0 + $1.deliveryFee }
        let collected = orders.reduce(0) { $0 + $1.paid }
        let costed = items.filter { $0.costOmr != nil }
        let cost = costed.reduce(0) { $0 + $1.costOmr! }
        let costedSales = costed.reduce(0) { $0 + $1.price }
        let discounts = orders.reduce(0) { $0 + $1.discount }
        let itemProfit = costedSales - cost - discounts
        let expenses = store.expenses.filter { inPeriod($0.spentOn) }
        let spent = expenses.reduce(0) { $0 + $1.omr }
        let net = itemProfit + delivery - spent
        let topExpenses = Dictionary(grouping: expenses, by: \.title).mapValues { $0.reduce(0) { $0 + $1.omr } }.sorted { $0.value > $1.value }
        let topBrands = Dictionary(grouping: items, by: { $0.brand ?? "أخرى" }).mapValues { $0.reduce(0) { $0 + $1.price } }.sorted { $0.value > $1.value }
        let all = store.allItems
        let owed = store.orders.reduce(0) { $0 + max(0, $1.remaining) }
        let held = store.orders.reduce(0) { $0 + max(0, $1.customerBalance) }
        var taxFree: [String: Double] = [:]
        let _ = store.orders.forEach { $0.taxFreePending.forEach { taxFree[$0.key, default: 0] += $0.value } }
        let wide = size == .regular
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: wide ? 4 : 2)
        let secCols = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: wide ? 2 : 1)

        ScrollView {
            VStack(spacing: 16) {
                Picker("", selection: $period) { ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                LazyVGrid(columns: cols, spacing: 10) {
                    StatCard(icon: "chart.bar.fill", label: "صافي الربح", value: Fmt.omr(net), hero: true)
                    StatCard(icon: "bag.fill", color: GH.blue, label: "المبيعات", value: Fmt.omr(sales))
                    Button { showExpenses = true } label: {
                        StatCard(icon: "arrow.down.circle.fill", color: GH.red, label: "المصاريف", value: Fmt.omr(spent))
                    }.buttonStyle(.plain)
                    StatCard(icon: "banknote.fill", color: GH.green, label: "المحصّل", value: Fmt.omr(collected))
                }
                LazyVGrid(columns: secCols, alignment: .leading, spacing: 16) {
                    Section_(header: "الأرباح", footer: costed.count < items.count ? "ربح القطع محسوب للقطع اللي مسجّل سعر شرائها فقط." : nil) {
                        KV("عدد الطلبات", "\(orders.count)")
                        KV("عدد القطع", "\(items.count)")
                        KV("مبيعات القطع", Fmt.omr(sales))
                        KV("تكلفة الشراء", Fmt.omr(cost))
                        if discounts > 0 { KV("− الخصومات (أكواد ونقاط)", Fmt.omr(discounts), color: GH.red) }
                        KV("ربح القطع", Fmt.omr(itemProfit), color: GH.green)
                        KV("+ رسوم التوصيل", Fmt.omr(delivery))
                        KV("− المصاريف", Fmt.omr(spent), color: GH.red)
                        KV("صافي الربح", Fmt.omr(net), strong: true, color: net < 0 ? GH.red : GH.burgundy)
                    }
                    Section_(header: "المصاريف", trailing: AnyView(Button { addExpense = true } label: { Label("إضافة", systemImage: "plus").font(.ghSmall) })) {
                        if topExpenses.isEmpty { Tile("ما في مصاريف في هذي الفترة", showChevron: false) }
                        ForEach(topExpenses.prefix(6), id: \.key) { KV($0.key, Fmt.omr($0.value)) }
                        RowDivider()
                        Button { showExpenses = true } label: { Tile("كل المصاريف") }.buttonStyle(.plain)
                    }
                    Section_(header: "الشغل الحالي") {
                        ForEach([ItemStatus.requested, .purchased, .arrived], id: \.self) { s in
                            Tile("قطع \(s.label)", value: "\(all.filter { $0.item.status == s }.count)", showChevron: false) {
                                Circle().fill(s.color).frame(width: 10, height: 10)
                            }
                        }
                        KV("مبالغ متبقية عند العملاء", Fmt.omr(owed), strong: true, color: owed > 0.0005 ? GH.red : GH.green)
                        KV("أرصدة العملاء عندك", Fmt.omr(held), color: GH.green)
                        KV("تاكس فري باقي تستلمه", taxFree.isEmpty ? "—" : taxFree.sorted { $0.key < $1.key }.map { Fmt.money($0.value, $0.key) }.joined(separator: " + "), color: GH.purple)
                    }
                    if !topBrands.isEmpty {
                        Section_(header: "أكثر البراندات مبيعاً") {
                            ForEach(topBrands.prefix(6), id: \.key) { KV($0.key, Fmt.omr($0.value)) }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("الملخص والأرباح")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { addExpense = true } label: { Image(systemName: "plus.circle.fill") } } }
        .sheet(isPresented: $addExpense) { ExpenseFormView(tripId: nil) }
        .navigationDestination(isPresented: $showExpenses) { ExpensesView() }
    }

    @State private var showExpenses = false
}

/// Every expense, general and per trip, newest first.
struct ExpensesView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var deleting: TripExpense?

    var body: some View {
        let list = store.expenses.sorted { ($0.spentOn ?? .distantPast) > ($1.spentOn ?? .distantPast) }
        ScrollView {
            VStack(spacing: 16) {
                if list.isEmpty {
                    EmptyState(icon: "arrow.down.circle", title: "ما في مصاريف", message: "سجّل مصاريف الشغل مثل الإعلانات والتغليف والشحن، أو مصاريف الرحلات من صفحة الرحلة.")
                } else {
                    Section_(header: nil) { KV("المجموع", Fmt.omr(list.reduce(0) { $0 + $1.omr }), strong: true) }
                    Section_(header: nil, footer: "اضغط على المصروف عشان تحذفه.") {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { RowDivider(inset: 60) }
                            let trip = store.trip(e.tripId)
                            Button { deleting = e } label: {
                                Tile(e.title, subtitle: ([Fmt.date(e.spentOn), trip?.name ?? "مصروف عام"] + (e.currency != "OMR" ? [Fmt.money(e.amount, e.currency)] : [])).joined(separator: " · "),
                                     value: Fmt.omr(e.omr), showChevron: false) {
                                    IconBox(icon: trip == nil ? "briefcase.fill" : "airplane", color: trip == nil ? GH.purple : GH.blue)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .navigationTitle("المصاريف")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus.circle.fill") } } }
        .sheet(isPresented: $adding) { ExpenseFormView(tripId: nil) }
        .confirmationDialog("حذف «\(deleting?.title ?? "")»؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) { if let e = deleting { Task { try? await store.deleteExpense(e.id) } } }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var api: Api
    @EnvironmentObject var store: Store
    @ObservedObject private var rates = Rates.shared
    @AppStorage("gh_face_id") private var faceId = false
    @State private var askLogout = false
    @State private var report = false

    var body: some View {
        List {
            Section {
                NavigationLink { NotificationSettingsView() } label: { row("bell.badge.fill", GH.red, "الإشعارات", "الطلبات، الدفعات، المناديب، العملاء…") }
                Button { report = true } label: { row("tablecells.fill", GH.green, "تقرير Excel شهري", nil) }
            }
            Section {
                NavigationLink { DeliveryTimesView() } label: {
                    row("clock.fill", GH.amber, "مدة التوصيل", "دبي \(store.settings.eta["dubai"]?.label ?? "") · أوروبا \(store.settings.eta["europe"]?.label ?? "")")
                }
                NavigationLink { CompanySettingsView() } label: { row("building.2.fill", Color(hex: 0xFF5856D6), "بيانات الشركة", "تطلع في الفاتورة") }
                if AppLock.available {
                    Toggle(isOn: Binding(get: { faceId }, set: { v in
                        Task {
                            if v { let ok = await AppLock.unlock(); if ok { faceId = true } } else { faceId = false }
                        }
                    })) { row("faceid", GH.burgundy, "قفل بالـ Face ID", nil) }
                }
                HStack {
                    row("arrow.2.circlepath", GH.blue, "أسعار الصرف", rates.isLive ? "محدّثة \(Fmt.date(rates.updatedAt))" : "تقريبية")
                    Spacer()
                    Text("1 € = \(rates.rateText("EUR")) · 1 د.إ = \(rates.rateText("AED"))").font(.ghSmall).foregroundStyle(GH.secondary)
                }
            }
            Section {
                Button("تسجيل خروج", role: .destructive) { askLogout = true }
            } footer: { Text(api.session?.name ?? "") }
            Text("GH Shopper · 2.0").font(.ghSmall).foregroundStyle(GH.secondary).frame(maxWidth: .infinity).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle("الإعدادات")
        .confirmationDialog("تسجيل خروج؟", isPresented: $askLogout, titleVisibility: .visible) {
            Button("خروج", role: .destructive) { api.logout() }
        }
        .sheet(isPresented: $report) { ReportMonthPicker() }
    }

    private func row(_ icon: String, _ color: Color, _ title: String, _ sub: String?) -> some View {
        HStack(spacing: 12) {
            IconBox(icon: icon, color: color, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(GH.label)
                if let sub { Text(sub).font(.ghSmall).foregroundStyle(GH.secondary) }
            }
        }
    }
}

struct CompanySettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var f: [String: String] = [:]
    @State private var saving = false
    @State private var error: String?
    @State private var loaded = false

    private func b(_ k: String) -> Binding<String> { Binding(get: { f[k] ?? "" }, set: { f[k] = $0 }) }

    var body: some View {
        Form {
            Section {
                FieldRow(label: "اسم الشركة", text: b("company_name"), placeholder: "GH Shopper")
                FieldRow(label: "بالإنجليزي", text: b("company_name_en"), placeholder: "GH Shopper")
                FieldRow(label: "السجل التجاري", text: b("cr_number"), placeholder: "رقم السجل")
                FieldRow(label: "الرقم الضريبي", text: b("tax_number"), placeholder: "اختياري")
                FieldRow(label: "الجوال", text: b("phone"), keyboard: .phonePad)
                FieldRow(label: "الانستقرام", text: b("instagram"), placeholder: "@ghshopper")
                FieldRow(label: "العنوان", text: b("address"), placeholder: "مسقط، عُمان")
            } footer: { Text("تطلع في رأس الفاتورة وأسفلها.") }
            Section {
                AmountRow(label: "لباب البيت", text: b("delivery_home_fee"))
                AmountRow(label: "من فرع الشركة", text: b("delivery_office_fee"))
            } header: { Text("أسعار التوصيل") } footer: {
                Text("تنحط تلقائياً لما تختار طريقة التوصيل في الطلب. لباب البيت: مندوبنا أو جيناكم. من الفرع: العميل يستلم من فرع الشركة.")
            }
            Section("بيانات التحويل البنكي") { TextField("اسم البنك، اسم الحساب، رقم الحساب / IBAN", text: b("bank_details"), axis: .vertical).lineLimit(2...6) }
            Section("ملاحظة أسفل الفاتورة") { TextField("مثلاً: العربون غير مسترد", text: b("invoice_note"), axis: .vertical).lineLimit(2...6) }
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle("بيانات الشركة")
        .toolbar { ToolbarItem(placement: .confirmationAction) { if saving { ProgressView() } else { Button("حفظ") { Task { await save() } }.bold() } } }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let s = store.settings
            f = ["company_name": s.companyName ?? "", "company_name_en": s.companyNameEn ?? "", "cr_number": s.crNumber ?? "", "tax_number": s.taxNumber ?? "",
                 "phone": s.phone ?? "", "instagram": s.instagram ?? "", "address": s.address ?? "", "bank_details": s.bankDetails ?? "",
                 "invoice_note": s.invoiceNote ?? "", "delivery_home_fee": numText(s.deliveryHomeFee, digits: 3), "delivery_office_fee": numText(s.deliveryOfficeFee, digits: 3)]
        }
        .errorAlert($error)
    }

    private func save() async {
        saving = true
        var d: [String: Any?] = [:]
        for k in ["company_name", "company_name_en", "cr_number", "tax_number", "phone", "instagram", "address", "bank_details", "invoice_note"] { d[k] = f[k]?.nilIfEmpty }
        d["delivery_home_fee"] = Fmt.parseAmount(f["delivery_home_fee"] ?? "")
        d["delivery_office_fee"] = Fmt.parseAmount(f["delivery_office_fee"] ?? "")
        do { try await store.saveSettings(d); dismiss() } catch { saving = false; self.error = error.localizedDescription }
    }
}

/// How long delivery takes from Dubai, from Europe and from stock in Oman.
struct DeliveryTimesView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var eta: [String: EtaRule] = [:]
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Form {
            ForEach(EtaRule.origins, id: \.0) { k, title in
                if let r = eta[k] {
                    Section {
                        Stepper("من: \(r.min)", value: Binding(get: { r.min }, set: { set(k, min: $0) }), in: 0...90)
                        Stepper("إلى: \(r.max)", value: Binding(get: { r.max }, set: { set(k, max: $0) }), in: 0...120)
                        Picker("", selection: Binding(get: { r.workDays }, set: { set(k, work: $0) })) {
                            Text("أيام عمل").tag(true); Text("أيام").tag(false)
                        }.pickerStyle(.segmented)
                    } header: { Text(title) } footer: { Text("يطلع للعميل: يوصلك خلال \(r.label)") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(GH.bg)
        .navigationTitle("مدة التوصيل")
        .toolbar { ToolbarItem(placement: .confirmationAction) { if saving { ProgressView() } else { Button("حفظ") { Task { await save() } }.bold() } } }
        .onAppear { if eta.isEmpty { eta = store.settings.eta } }
        .errorAlert($error)
    }

    private func set(_ k: String, min: Int? = nil, max: Int? = nil, work: Bool? = nil) {
        guard let r = eta[k] else { return }
        var a = Swift.min(90, Swift.max(0, min ?? r.min))
        var b = Swift.min(120, Swift.max(0, max ?? r.max))
        if min != nil && b < a { b = a }
        if max != nil && a > b { a = b }
        eta[k] = EtaRule(min: a, max: b, workDays: work ?? r.workDays)
    }

    private func save() async {
        saving = true
        do {
            try await store.saveSettings(["delivery_eta": eta.mapValues { $0.json }])
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}
