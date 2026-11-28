import SwiftUI

/// What needs doing today: buy, deliver, collect.
struct TodayView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @Environment(\.horizontalSizeClass) private var size
    @State private var newOrder = false
    @State private var scanning = false
    @State private var buying: OrderItem?
    @State private var story = false

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "صباح الخير" : (h < 18 ? "مساء الخير" : "مساء النور")
    }

    var body: some View {
        let d = TodayData(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Button { open(.search(today: false)) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(GH.secondary)
                        Text("ابحث في الطلبات والعملاء والمنتجات").foregroundStyle(GH.tertiary).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(height: 42)
                    .background(GH.card, in: RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
                }.buttonStyle(.plain)
                quickActions
                if !store.ready {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else {
                    stats(d)
                    sections(d)
                }
            }
            .padding(16)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .navigationTitle("اليوم")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { scanning = true } label: { Image(systemName: "qrcode.viewfinder") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { newOrder = true } label: { Image(systemName: "plus.circle.fill") }
            }
        }
        .sheet(isPresented: $newOrder) { OrderFormView { id in open(.order(id)) } }
        .sheet(isPresented: $scanning) { ScannerView { o in open(.order(o.id)) } }
        .sheet(item: $buying) { PurchaseFormView(item: $0) }
        .sheet(isPresented: $story) { StoryPickView() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).font(.ghTitle)
                Text(Fmt.date(Date()) + (store.syncing ? " · يحدّث…" : "")).font(.ghSub).foregroundStyle(GH.secondary)
            }
            Spacer()
            Image("Logo").resizable().scaledToFit().frame(height: 44)
        }
    }

    private var quickActions: some View {
        let actions: [(String, Color, String, () -> Void)] = [
            ("plus", GH.burgundy, "طلب جديد", { newOrder = true }),
            ("camera", GH.pink, "ستوري", { story = true }),
            ("bag", GH.gold, "المنتجات", { open(.page(.products)) }),
            ("sparkles", GH.blue, "طلبات القطع", { open(.page(.requests)) }),
            ("chart.pie", GH.green, "الأرباح", { open(.page(.summary)) }),
        ]
        return HStack(spacing: 8) {
            ForEach(actions, id: \.2) { a in
                Button(action: a.3) {
                    VStack(spacing: 6) {
                        IconBox(icon: a.0, color: a.1, size: 46)
                        Text(a.2).font(.ghSmall).foregroundStyle(GH.label).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func stats(_ d: TodayData) -> some View {
        let wide = size == .regular
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: wide ? 4 : 2)
        return VStack(spacing: 10) {
            Card {
                HStack(spacing: 0) {
                    Button { open(.search(today: true)) } label: { stripCell("doc.text.fill", GH.blue, "طلبات اليوم", "\(d.todayOrders.count)") }.buttonStyle(.plain)
                    Divider().frame(height: 44)
                    stripCell("bag.fill", GH.burgundy, "مبيعات اليوم", Fmt.plainOmr(d.todaySales))
                    Divider().frame(height: 44)
                    stripCell("banknote.fill", GH.green, "محصّل اليوم", Fmt.plainOmr(d.collectedToday))
                }
            }
            LazyVGrid(columns: cols, spacing: 10) {
                StatCard(icon: "chart.bar.fill", label: "مبيعات الشهر", value: Fmt.omr(d.monthSales), hero: true)
                StatCard(icon: "exclamationmark.circle.fill", color: GH.red, label: "عند العملاء", value: Fmt.omr(d.owed))
                StatCard(icon: "creditcard.fill", color: GH.green, label: "أرصدة العملاء عندك", value: Fmt.omr(d.held))
                StatCard(icon: "arrow.2.circlepath", color: GH.purple, label: "تاكس فري باقي",
                         value: d.taxFree.isEmpty ? "—" : d.taxFree.sorted { $0.key < $1.key }.map { Fmt.money($0.value, $0.key) }.joined(separator: " + "))
            }
        }
    }

    private func stripCell(_ icon: String, _ color: Color, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color)
                Text(label).font(.ghSmall).foregroundStyle(GH.secondary).lineLimit(1)
            }
            Text(value).font(Font_.plex(19, .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func sections(_ d: TodayData) -> some View {
        let wide = size == .regular
        let cols = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: wide ? 2 : 1)
        if d.nothingToDo {
            EmptyState(icon: "checkmark.seal", title: "كل شي تمام", message: "ما في شي يحتاج منك شغل اليوم.")
        }
        LazyVGrid(columns: cols, alignment: .leading, spacing: 16) {
            if !d.newRequests.isEmpty {
                Section_(header: "طلبات قطع جديدة · \(d.newRequests.count)") {
                    ForEach(Array(d.newRequests.prefix(5).enumerated()), id: \.element.id) { i, r in
                        if i > 0 { RowDivider() }
                        Button { open(.page(.requests)) } label: {
                            Tile(r.brand.map { "\($0) · \(r.name)" } ?? r.name, subtitle: r.customerName) { IconBox(icon: "sparkles", color: GH.blue) }
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !d.late.isEmpty {
                Section_(header: "متأخرة · \(d.late.count)") {
                    ForEach(Array(d.late.prefix(6).enumerated()), id: \.element.0.id) { i, e in
                        if i > 0 { RowDivider() }
                        RouteRow(route: .order(e.0.id)) {
                            Tile("\(store.customerName(e.0)) · \(e.0.invoiceNo)", subtitle: e.1) { IconBox(icon: "clock.fill", color: GH.red) }
                        }
                    }
                }
            }
            if !d.byDriver.isEmpty {
                Section_(header: "المناديب في التوصيل · \(d.byDriver.count)") {
                    ForEach(Array(d.byDriver.enumerated()), id: \.element.0) { i, e in
                        if i > 0 { RowDivider() }
                        driverRow(e.0, e.1)
                    }
                }
            }
            if !d.newOnline.isEmpty {
                Section_(header: "طلبات أونلاين جديدة · \(d.newOnline.count)") {
                    ForEach(Array(d.newOnline.prefix(8).enumerated()), id: \.element.id) { i, o in
                        if i > 0 { RowDivider() }
                        RouteRow(route: .order(o.id)) {
                            Tile(title: store.customerName(o), subtitle: [o.sourceLabel, o.invoiceNo, "\(o.activeItems.count) قطعة"].joined(separator: " · "),
                                 value: Fmt.omr(o.total)) { Avatar(name: store.customerName(o), size: 32) } trailing: {
                                if o.paidOnline { Badge("مدفوع", color: GH.green) }
                            }
                        }
                    }
                }
            }
            itemSection("خرجت للتوصيل", d.outForDelivery)
            itemSection("وصلت وتنتظر التسليم", d.toDeliver)
            itemSection("تنتظر الشراء", d.toBuy, buy: true)
            if !d.unpaid.isEmpty {
                Section_(header: "عليهم مبالغ · \(d.unpaid.count)") {
                    ForEach(Array(d.unpaid.prefix(8).enumerated()), id: \.element.id) { i, o in
                        if i > 0 { RowDivider() }
                        RouteRow(route: .order(o.id)) {
                            Tile(store.customerName(o), subtitle: o.invoiceNo, value: Fmt.omr(o.remaining), valueColor: GH.red) {
                                Avatar(name: store.customerName(o), size: 32)
                            }
                        }
                    }
                }
            }
        }
    }

    private func driverRow(_ driverId: String, _ orders: [Order]) -> some View {
        let name = store.driver(driverId)?.name ?? "مندوب"
        let onRoad = orders.filter { $0.driverStatus == .picked }.count
        let collect = orders.reduce(0) { $0 + max(0, $1.toCollect) }
        var sub = ["\(orders.count) طلب"]
        if onRoad > 0 { sub.append("في الطريق \(onRoad)") }
        if collect > 0 { sub.append("يحصّل \(Fmt.omr(collect))") }
        return RouteRow(route: .driver(driverId)) {
            Tile(title: name, subtitle: sub.joined(separator: " · ")) { Avatar(name: name, size: 32) } trailing: {
                Badge(onRoad > 0 ? "في الطريق" : "عنده", color: onRoad > 0 ? GH.amber : GH.blue)
            }
        }
    }

    @ViewBuilder
    private func itemSection(_ title: String, _ list: [(order: Order, item: OrderItem)], buy: Bool = false) -> some View {
        if !list.isEmpty {
            Section_(header: "\(title) · \(list.count)", footer: buy && list.count > 8 ? "تلقى القائمة كاملة مرتبة حسب البراند في الرحلات." : nil) {
                ForEach(Array(list.prefix(8).enumerated()), id: \.element.item.id) { i, e in
                    if i > 0 { RowDivider() }
                    let tile = Tile(e.item.title, subtitle: "\(store.customerName(e.order)) · \(e.order.invoiceNo)", value: Fmt.omr(e.item.price)) {
                        if let p = e.item.photoPath { Thumb(path: p, size: 38) }
                    }
                    if buy {
                        Button { buying = e.item } label: { tile }.buttonStyle(.plain)
                    } else {
                        RouteRow(route: .order(e.order.id)) { tile }
                    }
                }
            }
        }
    }
}

/// Numbers and lists for the Today screen.
@MainActor
struct TodayData {
    var monthSales = 0.0, owed = 0.0, held = 0.0, todaySales = 0.0, collectedToday = 0.0
    var todayOrders: [Order] = []
    var toBuy: [(order: Order, item: OrderItem)] = []
    var toDeliver: [(order: Order, item: OrderItem)] = []
    var outForDelivery: [(order: Order, item: OrderItem)] = []
    var unpaid: [Order] = []
    var newRequests: [PieceRequest] = []
    var newOnline: [Order] = []
    var late: [(Order, String)] = []
    var byDriver: [(String, [Order])] = []
    var taxFree: [String: Double] = [:]

    var nothingToDo: Bool {
        newRequests.isEmpty && newOnline.isEmpty && toBuy.isEmpty && toDeliver.isEmpty && outForDelivery.isEmpty
            && unpaid.isEmpty && byDriver.isEmpty && late.isEmpty
    }

    init(_ store: Store) {
        let cal = Calendar.current
        let now = Date()
        for o in store.orders {
            if let c = o.createdAt, cal.isDate(c, equalTo: now, toGranularity: .month) { monthSales += o.netSales }
            if let c = o.createdAt, cal.isDateInToday(c) { todayOrders.append(o); todaySales += o.netSales }
            owed += max(0, o.remaining)
            held += max(0, o.customerBalance)
            collectedToday += o.payments.filter { $0.paidOn.map(cal.isDateInToday) ?? false }.reduce(0) { $0 + $1.amount }
            if o.hasBalance { unpaid.append(o) }
            if o.fromStore && o.overallStatus == .requested { newOnline.append(o) }
            o.taxFreePending.forEach { taxFree[$0.key, default: 0] += $0.value }

            let st = o.overallStatus
            if st != .delivered && !o.activeItems.isEmpty {
                let age = o.createdAt.map { cal.dateComponents([.day], from: $0, to: now).day ?? 0 } ?? 0
                if st == .arrived {
                    let arrived = o.events.last { $0.type == "arrived" && $0.at != nil }?.at
                    let waited = arrived.map { cal.dateComponents([.day], from: $0, to: now).day ?? 0 } ?? 0
                    if waited >= 3 { late.append((o, "وصلت من \(waited) أيام وما تسلّمت")) }
                } else if age >= 14 {
                    late.append((o, "مفتوح من \(age) يوم · \(st.label)"))
                }
            }
        }
        let items = store.allItems
        toBuy = items.filter { $0.item.status == .requested }
        toDeliver = items.filter { $0.item.status == .arrived }
        outForDelivery = items.filter { $0.item.status == .outForDelivery }
        newRequests = store.requests.filter { $0.status == "pending" }
        var drv: [String: [Order]] = [:]
        for o in store.withDrivers { drv[o.driverId!, default: []].append(o) }
        byDriver = drv.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}
