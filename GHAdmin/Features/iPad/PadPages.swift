import SwiftUI
import Charts

// iPad home and orders: a full-width dashboard in the GH identity
// (ivory page, maroon and gold, flat cards, IBM Plex Sans Arabic).

private enum PadPeriod: String, CaseIterable, Identifiable {
    case month = "هذا الشهر", lastMonth = "الشهر الماضي", year = "هذي السنة"
    var id: String { rawValue }

    /// [start, end) of this period and of the one before it.
    func ranges(_ now: Date = Date()) -> (cur: DateInterval, prev: DateInterval) {
        let cal = Calendar.current
        func month(_ offset: Int) -> DateInterval {
            let d = cal.date(byAdding: .month, value: offset, to: now)!
            return cal.dateInterval(of: .month, for: d)!
        }
        switch self {
        case .month: return (month(0), month(-1))
        case .lastMonth: return (month(-1), month(-2))
        case .year:
            let y = cal.dateInterval(of: .year, for: now)!
            return (y, cal.dateInterval(of: .year, for: cal.date(byAdding: .year, value: -1, to: now)!)!)
        }
    }
}

/// Flat brand palette for charts.
private let padPalette: [Color] = [GH.burgundyDeep, GH.gold, Color(hex: 0xFF8C5A3C), Color(hex: 0xFFC9B79A), Color(hex: 0xFF6F7556), Color(hex: 0xFFB9AEA7)]

private func change(_ cur: Double, _ prev: Double) -> Double? {
    guard prev > 0.0005 else { return nil }
    return (cur - prev) / prev * 100
}

/// White card with the soft GH shadow.
struct PadCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(GH.card))
            .shadow(color: GH.shadowColor, radius: 14, y: 6)
    }
}

/// Small "+12٪" pill (green up, red down), flat.
struct TrendPill: View {
    let pct: Double?
    var onDark = false
    var body: some View {
        if let p = pct {
            let up = p >= 0
            HStack(spacing: 2) {
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right").font(.system(size: 10, weight: .bold))
                Text("\(Int(abs(p).rounded()))٪").font(.gh(12, .semibold))
            }
            .foregroundStyle(onDark ? GH.goldLight : (up ? GH.green : GH.red))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(onDark ? Color.white.opacity(0.12) : (up ? GH.green : GH.red).opacity(0.12)))
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

private struct KPI: View {
    let title: String
    let value: String
    let pct: Double?
    let icon: String
    var hero = false
    var note = "مقارنة بالفترة اللي قبلها"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.gh(14, .medium)).foregroundStyle(hero ? GH.goldLight : GH.secondary)
                Spacer()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(hero ? GH.burgundyDeep : GH.burgundy)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(hero ? GH.goldLight : GH.burgundy.opacity(0.09)))
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(.gh(26, .bold)).monospacedDigit().foregroundStyle(hero ? .white : GH.label)
                    .lineLimit(1).minimumScaleFactor(0.5)
                TrendPill(pct: pct, onDark: hero)
            }
            Text(note).font(.gh(11.5)).foregroundStyle(hero ? .white.opacity(0.6) : GH.tertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(hero ? GH.burgundyDeep : GH.card))
        .shadow(color: GH.shadowColor, radius: 14, y: 6)
    }
}

// MARK: - Home (اليوم)

@MainActor
struct PadDashboard: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var api = Api.shared
    @AppStorage("gh_tab") private var tab = 0
    @State private var period: PadPeriod = .month

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "صباح الخير" : (h < 18 ? "مساء الخير" : "مساء النور")
    }

    var body: some View {
        let r = period.ranges()
        let cur = store.orders.filter { $0.createdAt.map(r.cur.contains) ?? false }
        let prev = store.orders.filter { $0.createdAt.map(r.prev.contains) ?? false }
        let sales = cur.reduce(0) { $0 + $1.netSales }, salesPrev = prev.reduce(0) { $0 + $1.netSales }
        let profit = cur.reduce(0) { $0 + $1.itemProfit }, profitPrev = prev.reduce(0) { $0 + $1.itemProfit }
        let collected = store.orders.flatMap(\.payments).filter { $0.paidOn.map(r.cur.contains) ?? false }.reduce(0) { $0 + $1.amount }
        let collectedPrev = store.orders.flatMap(\.payments).filter { $0.paidOn.map(r.prev.contains) ?? false }.reduce(0) { $0 + $1.amount }
        let toBuy = store.orders.filter { $0.overallStatus == .requested }
        let owed = store.orders.reduce(0) { $0 + max(0, $1.remaining) }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                HStack(alignment: .top, spacing: 16) {
                    Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                        GridRow {
                            KPI(title: "المبيعات", value: omr(sales), pct: change(sales, salesPrev), icon: "chart.line.uptrend.xyaxis", hero: true)
                            KPI(title: "الطلبات", value: "\(cur.count)", pct: change(Double(cur.count), Double(prev.count)), icon: "doc.text")
                        }
                        GridRow {
                            KPI(title: "ربح القطع", value: omr(profit), pct: change(profit, profitPrev), icon: "sum")
                            KPI(title: "المحصّل", value: omr(collected), pct: change(collected, collectedPrev), icon: "banknote")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    revenue(cur, range: r.cur).frame(maxWidth: .infinity)
                }
                .frame(height: 316)
                HStack(alignment: .top, spacing: 16) {
                    action(count: toBuy.count, unit: "طلب", text: "بانتظار الشراء", sub: "اضغط عشان تشوفها", icon: "bag") { tab = 1 }
                    action(count: store.chatsUnread, unit: "رسالة", text: "تنتظر ردك", sub: "محادثات العملاء", icon: "bubble.left.and.bubble.right") { pushPage(ChatsPage()) }
                    action(count: store.requests.filter(\.isOpen).count, unit: "طلب قطعة", text: "مفتوح", sub: owed > 0.0005 ? "عند العملاء \(omr(owed))" : "كل المبالغ محصّلة", icon: "sparkles") { pushPage(RequestsPage()) }
                }
                .frame(height: 150)
                HStack(alignment: .top, spacing: 16) {
                    brands(cur).frame(maxWidth: .infinity)
                    latest.frame(maxWidth: .infinity)
                }
                .frame(minHeight: 330)
            }
            .padding(24)
        }
        .refreshable { await store.refresh() }
        .background(GH.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(greeting) \(api.session?.name.split(separator: " ").first.map(String.init) ?? "")").font(.gh(30, .bold)).foregroundStyle(GH.label)
                Text("هذا اللي صاير في GH Shopper · \(dateStr(Date()))").font(.gh(14)).foregroundStyle(GH.secondary)
            }
            Spacer()
            Button { pushPage(SearchPage(todayOnly: false, initialQuery: "", initialProducts: nil)) } label: {
                Label("بحث", systemImage: "magnifyingglass").font(.gh(14, .medium)).foregroundStyle(GH.secondary)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Capsule().fill(GH.card)).shadow(color: GH.shadowColor, radius: 6, y: 2)
            }.buttonStyle(.plain)
            Menu {
                ForEach(PadPeriod.allCases) { p in Button(p.rawValue) { period = p } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text(period.rawValue)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .font(.gh(14, .medium)).foregroundStyle(GH.label)
                .padding(.horizontal, 16).frame(height: 40)
                .background(Capsule().fill(GH.card)).shadow(color: GH.shadowColor, radius: 6, y: 2)
            }
            Button { Task { await newOrder(assistant: true) } } label: {
                Label("المساعد", systemImage: "wand.and.stars").font(.gh(14, .semibold)).foregroundStyle(GH.burgundy)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Capsule().fill(GH.card)).shadow(color: GH.shadowColor, radius: 6, y: 2)
            }.buttonStyle(.plain)
            Button { Task { await newOrder() } } label: {
                Label("طلب جديد", systemImage: "plus").font(.gh(14, .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 40)
                    .background(Capsule().fill(GH.burgundy))
            }.buttonStyle(.plain)
        }
    }

    /// Sales per day (per month for the year view): maroon bars, the best one in gold.
    private func revenue(_ orders: [Order], range: DateInterval) -> some View {
        let cal = Calendar.current
        let byYear = period == .year
        var buckets: [(Date, Double)] = []
        var d = range.start
        while d < range.end && d <= Date() {
            let next = cal.date(byAdding: byYear ? .month : .day, value: 1, to: d)!
            let sum = orders.filter { ($0.createdAt ?? .distantPast) >= d && ($0.createdAt ?? .distantPast) < next }.reduce(0) { $0 + $1.netSales }
            buckets.append((d, sum))
            d = next
        }
        let best = buckets.max { $0.1 < $1.1 }
        return PadCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("المبيعات").font(.gh(16, .semibold)).foregroundStyle(GH.label)
                    Text(byYear ? "حسب الشهر" : "حسب اليوم").font(.gh(12)).foregroundStyle(GH.tertiary)
                    Spacer()
                    if let best, best.1 > 0 {
                        Text("أعلى: \(omr(best.1))").font(.gh(12, .medium)).foregroundStyle(GH.gold)
                    }
                }
                if buckets.allSatisfy({ $0.1 <= 0 }) {
                    Text("ما في مبيعات في هذي الفترة").font(.gh(14)).foregroundStyle(GH.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                Chart(buckets, id: \.0) { b in
                    BarMark(x: .value("اليوم", b.0, unit: byYear ? .month : .day), y: .value("المبيعات", b.1))
                        .foregroundStyle(b.0 == best?.0 && b.1 > 0 ? GH.gold : GH.burgundyDeep)
                        .cornerRadius(4)
                }
                .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(GH.separator); AxisValueLabel().font(.gh(10)) } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { _ in AxisValueLabel(format: byYear ? .dateTime.month(.abbreviated) : .dateTime.day()).font(.gh(10)) } }
                .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
    }

    private func action(count: Int, unit: String, text: String, sub: String, icon: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            PadCard {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(GH.burgundy)
                            .frame(width: 38, height: 38).background(Circle().fill(GH.burgundy.opacity(0.09)))
                        Spacer()
                        Image(systemName: "arrow.up.left").font(.system(size: 13, weight: .bold)).foregroundStyle(GH.burgundy)
                            .frame(width: 32, height: 32).background(Circle().stroke(GH.border))
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(count)").font(.gh(38, .bold)).monospacedDigit().foregroundStyle(GH.label)
                        Text(unit).font(.gh(17, .medium)).foregroundStyle(GH.label)
                        Text(text).font(.gh(15)).foregroundStyle(GH.secondary)
                    }
                    Text(sub).font(.gh(12.5)).foregroundStyle(GH.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Share of sales per brand (top five + the rest).
    private func brands(_ orders: [Order]) -> some View {
        var sums: [String: Double] = [:]
        for o in orders { for i in o.activeItems { sums[(i.brand ?? "").isEmpty ? "أخرى" : i.brand!, default: 0] += i.price } }
        let sorted = sums.sorted { $0.value > $1.value }
        var top = Array(sorted.prefix(5)).map { ($0.key, $0.value) }
        let rest = sorted.dropFirst(5).reduce(0) { $0 + $1.value }
        if rest > 0 { top.append(("البقية", rest)) }
        let total = top.reduce(0) { $0 + $1.1 }
        return PadCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("المبيعات حسب البراند").font(.gh(16, .semibold)).foregroundStyle(GH.label)
                if top.isEmpty {
                    Text("ما في مبيعات في هذي الفترة").font(.gh(14)).foregroundStyle(GH.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 22) {
                        Chart(Array(top.enumerated()), id: \.offset) { k, e in
                            SectorMark(angle: .value("المبيعات", e.1), innerRadius: .ratio(0.62), angularInset: 2)
                                .foregroundStyle(padPalette[k % padPalette.count])
                                .cornerRadius(3)
                        }
                        .chartOverlay { _ in
                            VStack(spacing: 0) {
                                Text(omr(total)).font(.gh(15, .bold)).foregroundStyle(GH.label).minimumScaleFactor(0.5).lineLimit(1)
                                Text("المجموع").font(.gh(11)).foregroundStyle(GH.secondary)
                            }
                            .frame(width: 100)
                        }
                        .frame(width: 190, height: 190)
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(top.enumerated()), id: \.offset) { k, e in
                                HStack(spacing: 8) {
                                    Circle().fill(padPalette[k % padPalette.count]).frame(width: 10, height: 10)
                                    Text(e.0).font(.gh(14)).foregroundStyle(GH.label).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text("\(Int((e.1 / max(total, 0.001) * 100).rounded()))٪").font(.gh(13, .semibold)).foregroundStyle(GH.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var latest: some View {
        let list = store.orders.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }.prefix(6)
        return PadCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("آخر الطلبات").font(.gh(16, .semibold)).foregroundStyle(GH.label)
                    Spacer()
                    Button("الكل") { tab = 1 }.font(.gh(13, .medium)).foregroundStyle(GH.burgundy)
                }
                .padding(18)
                ForEach(Array(list.enumerated()), id: \.element.id) { k, o in
                    if k > 0 { Rectangle().fill(GH.separator).frame(height: 0.5).padding(.horizontal, 18) }
                    Button { pushPage(OrderDetailPage(orderId: o.id)) } label: {
                        HStack(spacing: 12) {
                            Avatar(store.customerName(o), size: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(store.customerName(o)).font(.gh(14.5, .semibold)).foregroundStyle(GH.label).lineLimit(1)
                                Text(o.invoiceNo).font(.gh(12)).foregroundStyle(GH.secondary)
                            }
                            Spacer(minLength: 6)
                            PadStatus(status: o.overallStatus).fixedSize()
                            Text(omr(o.total)).font(.gh(14, .semibold)).monospacedDigit().foregroundStyle(GH.label).lineLimit(1).fixedSize()
                        }
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 8)
            }
        }
    }

    private func newOrder(assistant: Bool = false) async {
        let id: String? = await Nav.shared.presentForResult { done in OrderFormPage(assistant: assistant, done: done) }
        if let id { pushPage(OrderDetailPage(orderId: id)) }
    }
}

/// Status as a flat pill with a coloured dot.
struct PadStatus: View {
    let status: ItemStatus
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(status.color).frame(width: 7, height: 7)
            Text(status.label).font(.gh(12, .medium)).foregroundStyle(GH.label).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(status.color.opacity(0.1)))
    }
}

// MARK: - Orders table

@MainActor
struct PadOrders: View {
    @ObservedObject private var store = Store.shared
    @State private var status: ItemStatus?
    @State private var unpaid = false
    @State private var query = ""
    @State private var limit = 50

    private let cards: [ItemStatus] = [.requested, .purchased, .arrived, .delivered]

    var body: some View {
        let week = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = store.orders
            .filter { status == nil || $0.overallStatus == status }
            .filter { !unpaid || $0.hasBalance }
            .filter { o in
                q.isEmpty || ([store.customerName(o), store.customer(o.customerId)?.phone ?? "", o.invoiceNo, "\(o.orderNo)"]
                              + o.items.map { "\($0.brand ?? "") \($0.name)" }).joined(separator: " ").lowercased().contains(q)
            }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }

        GeometryReader { g in
        let narrow = g.size.width < 980
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("الطلبات").font(.gh(30, .bold)).foregroundStyle(GH.label)
                    Spacer()
                    Button { Task { @MainActor in await scanAndOpen() } } label: {
                        Image(systemName: "qrcode.viewfinder").font(.system(size: 17)).foregroundStyle(GH.label)
                            .frame(width: 40, height: 40).background(Circle().fill(GH.card)).shadow(color: GH.shadowColor, radius: 6, y: 2)
                    }.buttonStyle(.plain)
                    Button { Task { await newOrder() } } label: {
                        Label("طلب جديد", systemImage: "plus").font(.gh(14, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(GH.burgundy))
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 14) {
                    ForEach(cards, id: \.self) { s in
                        let all = store.orders.filter { $0.overallStatus == s }
                        let fresh = all.filter { ($0.createdAt ?? .distantPast) >= week }.count
                        statusCard(s, count: all.count, amount: all.reduce(0) { $0 + $1.total }, fresh: fresh)
                    }
                }
                .frame(height: 118)
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(GH.secondary)
                        TextField("بحث بالاسم أو الرقم أو القطعة أو الفاتورة", text: $query).font(.gh(14))
                    }
                    .padding(.horizontal, 14).frame(height: 42).frame(maxWidth: 380)
                    .background(Capsule().fill(GH.card))
                    Text("\(list.count) طلب").font(.gh(13)).foregroundStyle(GH.secondary)
                    Spacer()
                    chip("عليها مبلغ", on: unpaid) { unpaid.toggle() }
                    if status != nil || unpaid || !q.isEmpty {
                        Button("مسح الكل") { status = nil; unpaid = false; query = "" }.font(.gh(13, .medium)).foregroundStyle(GH.burgundy)
                    }
                }
                PadCard(padding: 0) {
                    VStack(spacing: 0) {
                        header(narrow)
                        ForEach(Array(list.prefix(limit).enumerated()), id: \.element.id) { _, o in
                            Rectangle().fill(GH.separator).frame(height: 0.5)
                            Button { pushPage(OrderDetailPage(orderId: o.id)) } label: { orderRow(o, narrow: narrow) }.buttonStyle(.plain)
                        }
                        if list.isEmpty {
                            Text("ما في طلبات").font(.gh(14)).foregroundStyle(GH.secondary).padding(30)
                        }
                        if list.count > limit {
                            Rectangle().fill(GH.separator).frame(height: 0.5)
                            Button("عرض المزيد (\(list.count - limit))") { limit += 50 }.font(.gh(14, .medium)).foregroundStyle(GH.burgundy).padding(14)
                        }
                    }
                }
            }
            .padding(24)
        }
        .refreshable { await store.refresh() }
        }
        .background(GH.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func statusCard(_ s: ItemStatus, count: Int, amount: Double, fresh: Int) -> some View {
        let on = status == s
        return Button { status = on ? nil : s } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(on ? GH.goldLight : s.color).frame(width: 8, height: 8)
                    Text(s.label).font(.gh(13.5, .medium)).foregroundStyle(on ? GH.goldLight : GH.secondary)
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(count)").font(.gh(30, .bold)).monospacedDigit().foregroundStyle(on ? .white : GH.label)
                    if fresh > 0 {
                        Text("+\(fresh) هالأسبوع").font(.gh(11.5, .medium)).foregroundStyle(on ? GH.goldLight : GH.green)
                    }
                }
                Text(omr(amount)).font(.gh(12)).foregroundStyle(on ? .white.opacity(0.7) : GH.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(on ? GH.burgundyDeep : GH.card))
            .shadow(color: GH.shadowColor, radius: 12, y: 5)
        }
        .buttonStyle(.plain)
    }

    private func chip(_ t: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(t).font(.gh(13, .medium)).foregroundStyle(on ? .white : GH.label)
                .padding(.horizontal, 14).frame(height: 34)
                .background(Capsule().fill(on ? GH.burgundy : GH.card))
                .overlay(Capsule().stroke(on ? Color.clear : GH.border))
        }.buttonStyle(.plain)
    }

    /// Column titles; portrait drops the pieces and date columns.
    private func header(_ narrow: Bool) -> some View {
        HStack(spacing: 12) {
            h("رقم الفاتورة").frame(width: narrow ? 86 : 110, alignment: .leading)
            h("العميل").frame(minWidth: 120, maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            if !narrow { h("القطع").frame(minWidth: 100, maxWidth: .infinity, alignment: .leading) }
            h("المبلغ").frame(width: 104, alignment: .leading)
            if !narrow { h("التاريخ").frame(width: 88, alignment: .leading) }
            h("الدفع").frame(width: narrow ? 96 : 116, alignment: .leading)
            h("الحالة").frame(width: 122, alignment: .leading)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(GH.panel.opacity(0.6))
    }

    private func h(_ t: String) -> some View { Text(t).font(.gh(12, .medium)).foregroundStyle(GH.secondary).lineLimit(1) }

    private func orderRow(_ o: Order, narrow: Bool) -> some View {
        let c = store.customer(o.customerId)
        return HStack(spacing: 12) {
            Text(o.invoiceNo).font(.gh(13.5, .semibold)).foregroundStyle(GH.label).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: narrow ? 86 : 110, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(c?.name ?? "—").font(.gh(14, .semibold)).foregroundStyle(GH.label).lineLimit(1)
                Text(narrow ? (o.activeItems.first.map { $0.brand ?? $0.name } ?? dateStr(o.createdAt)) : (c?.phone ?? ""))
                    .font(.gh(11.5)).foregroundStyle(GH.tertiary).lineLimit(1)
            }
            .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading).layoutPriority(1)
            if !narrow {
                Text(o.activeItems.prefix(2).map { $0.brand ?? $0.name }.joined(separator: "، ") + (o.activeItems.count > 2 ? " +\(o.activeItems.count - 2)" : ""))
                    .font(.gh(13)).foregroundStyle(GH.secondary).lineLimit(1)
                    .frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
            }
            Text(omr(o.total)).font(.gh(13.5, .semibold)).monospacedDigit().foregroundStyle(GH.label).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 104, alignment: .leading)
            if !narrow { Text(dateStr(o.createdAt)).font(.gh(12.5)).foregroundStyle(GH.secondary).frame(width: 88, alignment: .leading) }
            Group {
                if o.hasBalance {
                    Text("باقي \(omr(o.remaining))").foregroundStyle(GH.red)
                } else {
                    Text(o.paidOnline ? "مدفوع أونلاين" : "مدفوع").foregroundStyle(GH.green)
                }
            }
            .font(.gh(12, .medium)).lineLimit(1).minimumScaleFactor(0.6).frame(width: narrow ? 96 : 116, alignment: .leading)
            PadStatus(status: o.overallStatus).frame(width: 122, alignment: .leading)
        }
        .padding(.horizontal, 18).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func newOrder() async {
        let id: String? = await Nav.shared.presentForResult { done in OrderFormPage(done: done) }
        if let id { pushPage(OrderDetailPage(orderId: id)) }
    }
}


// MARK: - Shared header

/// Page title with actions on the other side.
struct PadHeader<Actions: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.gh(30, .bold)).foregroundStyle(GH.label)
                if let subtitle { Text(subtitle).font(.gh(14)).foregroundStyle(GH.secondary) }
            }
            Spacer()
            actions()
        }
    }
}

/// Flat maroon pill button.
struct PadPrimary: View {
    let title: String
    var icon = "plus"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.gh(14, .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(GH.burgundy))
        }.buttonStyle(.plain)
    }
}

/// Search field in a white capsule.
struct PadSearch: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(GH.secondary)
            TextField(placeholder, text: $text).font(.gh(14))
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(GH.tertiary) }.buttonStyle(.plain) }
        }
        .padding(.horizontal, 14).frame(height: 42).frame(maxWidth: 380)
        .background(Capsule().fill(GH.card))
    }
}

/// Small stat card (title, big number, note); maroon when selected.
struct PadStat: View {
    let title: String
    let value: String
    var note: String? = nil
    var dot: Color = GH.gold
    var on = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(on ? GH.goldLight : dot).frame(width: 8, height: 8)
                Text(title).font(.gh(13.5, .medium)).foregroundStyle(on ? GH.goldLight : GH.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(value).font(.gh(28, .bold)).monospacedDigit().foregroundStyle(on ? .white : GH.label).lineLimit(1).minimumScaleFactor(0.5)
            if let note { Text(note).font(.gh(12)).foregroundStyle(on ? .white.opacity(0.7) : GH.tertiary).lineLimit(1) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(on ? GH.burgundyDeep : GH.card))
        .shadow(color: GH.shadowColor, radius: 12, y: 5)
    }
}

func padTier(_ c: Customer) -> (name: String, color: Color) {
    let t = (c.loyaltyTier ?? "").lowercased()
    if t == "black" || t == "أسود" || (t.isEmpty && c.loyaltyPoints >= 50000) { return ("أسود", Color(hex: 0xFF111111)) }
    if t == "burgundy" || t == "عنابي" || (t.isEmpty && c.loyaltyPoints >= 20000) { return ("عنابي", GH.burgundyDeep) }
    return ("بيج", Color(hex: 0xFFC9B79A))
}

// MARK: - Customers

@MainActor
struct PadCustomers: View {
    enum Filter: String, CaseIterable { case all = "كل العملاء", owing = "عليهم مبالغ", new = "جدد هالشهر", vip = "عنابي وأسود" }
    @ObservedObject private var store = Store.shared
    @State private var filter: Filter = .all
    @State private var query = ""
    @State private var limit = 60

    var body: some View {
        let month = Calendar.current.dateInterval(of: .month, for: Date())!
        let rows: [(c: Customer, orders: [Order], spent: Double, owed: Double, last: Date?)] = store.customers.map { c in
            let os = store.ordersOf(c.id)
            return (c, os, os.reduce(0) { $0 + $1.netSales }, os.reduce(0) { $0 + max(0, $1.remaining) }, os.compactMap(\.createdAt).max())
        }
        let isNew: (Order) -> Bool = { month.contains($0.createdAt ?? .distantPast) }
        let firstOrderThisMonth = rows.filter { r in !r.orders.isEmpty && r.orders.allSatisfy(isNew) }
        let q = normalizeDigits(query).lowercased()
        let list = rows
            .filter { r in
                switch filter {
                case .all: return true
                case .owing: return r.owed > 0.0005
                case .new: return !r.orders.isEmpty && r.orders.allSatisfy(isNew)
                case .vip: return padTier(r.c).name != "بيج"
                }
            }
            .filter { q.isEmpty || ($0.c.name + " " + ($0.c.phone ?? "") + " " + ($0.c.city ?? "")).lowercased().contains(q) }
            .sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }

        GeometryReader { g in
            let narrow = g.size.width < 980
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PadHeader(title: "العملاء", subtitle: "\(store.customers.count) عميل") {
                        PadPrimary(title: "عميل جديد", icon: "person.badge.plus") { presentForm(CustomerFormPage()) }
                    }
                    HStack(spacing: 14) {
                        stat(.all, value: "\(rows.count)", note: "اشتروا \(omr(rows.reduce(0) { $0 + $1.spent }))")
                        stat(.owing, value: "\(rows.filter { $0.owed > 0.0005 }.count)", note: omr(rows.reduce(0) { $0 + $1.owed }), dot: GH.red)
                        stat(.new, value: "\(firstOrderThisMonth.count)", note: "أول طلب لهم هالشهر", dot: GH.green)
                        stat(.vip, value: "\(rows.filter { padTier($0.c).name != "بيج" }.count)", note: "فئة عنابي وأسود", dot: GH.burgundy)
                    }
                    .frame(height: 118)
                    HStack(spacing: 10) {
                        PadSearch(placeholder: "بحث بالاسم أو الرقم أو المنطقة", text: $query)
                        Text("\(list.count) عميل").font(.gh(13)).foregroundStyle(GH.secondary)
                        Spacer()
                    }
                    PadCard(padding: 0) {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                h("العميل").frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
                                if !narrow { h("المنطقة").frame(width: 110, alignment: .leading) }
                                h("الطلبات").frame(width: 70, alignment: .leading)
                                h("اشترى").frame(width: 110, alignment: .leading)
                                h("عليه").frame(width: 100, alignment: .leading)
                                if !narrow { h("آخر طلب").frame(width: 90, alignment: .leading) }
                                h("الفئة").frame(width: 70, alignment: .leading)
                            }
                            .padding(.horizontal, 18).padding(.vertical, 12).background(GH.panel.opacity(0.6))
                            ForEach(list.prefix(limit), id: \.c.id) { r in
                                Rectangle().fill(GH.separator).frame(height: 0.5)
                                Button { pushPage(CustomerDetailPage(customerId: r.c.id)) } label: { row(r, narrow: narrow) }.buttonStyle(.plain)
                            }
                            if list.isEmpty { Text("ما في عملاء").font(.gh(14)).foregroundStyle(GH.secondary).padding(30) }
                            if list.count > limit {
                                Rectangle().fill(GH.separator).frame(height: 0.5)
                                Button("عرض المزيد (\(list.count - limit))") { limit += 60 }.font(.gh(14, .medium)).foregroundStyle(GH.burgundy).padding(14)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .refreshable { await store.refresh() }
        }
        .background(GH.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func stat(_ f: Filter, value: String, note: String, dot: Color = GH.gold) -> some View {
        Button { filter = filter == f ? .all : f } label: {
            PadStat(title: f.rawValue, value: value, note: note, dot: dot, on: filter == f && f != .all)
        }.buttonStyle(.plain)
    }

    private func h(_ t: String) -> some View { Text(t).font(.gh(12, .medium)).foregroundStyle(GH.secondary).lineLimit(1) }

    private func row(_ r: (c: Customer, orders: [Order], spent: Double, owed: Double, last: Date?), narrow: Bool) -> some View {
        let tier = padTier(r.c)
        return HStack(spacing: 12) {
            HStack(spacing: 10) {
                Avatar(r.c.name, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.c.name).font(.gh(14, .semibold)).foregroundStyle(GH.label).lineLimit(1)
                    Text(prettyPhone(r.c.phone) ?? "—").font(.gh(11.5)).foregroundStyle(GH.tertiary).lineLimit(1)
                }
            }
            .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            if !narrow { Text(r.c.city ?? "—").font(.gh(13)).foregroundStyle(GH.secondary).lineLimit(1).frame(width: 110, alignment: .leading) }
            Text("\(r.orders.count)").font(.gh(13.5, .semibold)).foregroundStyle(GH.label).frame(width: 70, alignment: .leading)
            Text(omr(r.spent)).font(.gh(13, .semibold)).monospacedDigit().foregroundStyle(GH.label).lineLimit(1).minimumScaleFactor(0.7).frame(width: 110, alignment: .leading)
            Text(r.owed > 0.0005 ? omr(r.owed) : "—").font(.gh(12.5, .medium)).foregroundStyle(r.owed > 0.0005 ? GH.red : GH.tertiary)
                .lineLimit(1).minimumScaleFactor(0.7).frame(width: 100, alignment: .leading)
            if !narrow { Text(dateStr(r.last)).font(.gh(12.5)).foregroundStyle(GH.secondary).frame(width: 90, alignment: .leading) }
            HStack(spacing: 5) {
                Circle().fill(tier.color).frame(width: 9, height: 9).overlay(Circle().stroke(GH.border, lineWidth: 0.5))
                Text(tier.name).font(.gh(12, .medium)).foregroundStyle(GH.label)
            }
            .frame(width: 70, alignment: .leading)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - Trips

@MainActor
struct PadTrips: View {
    @ObservedObject private var store = Store.shared

    private struct Row: Identifiable {
        let trip: Trip
        let orders: Int, toBuy: Int, pieces: Int
        let sales: Double, cost: Double, spent: Double
        var id: String { trip.id }
        var profit: Double { sales - cost - spent }
        var bought: Double { pieces == 0 ? 0 : Double(pieces - toBuy) / Double(pieces) }
    }

    var body: some View {
        let rows: [Row] = store.trips.map { t in
            let os = store.ordersOfTrip(t.id)
            let items = os.flatMap(\.activeItems)
            return Row(trip: t, orders: os.count, toBuy: items.filter { $0.status == .requested }.count, pieces: items.count,
                       sales: os.reduce(0) { $0 + $1.netSales }, cost: os.reduce(0) { $0 + $1.costOmr },
                       spent: store.expensesOf(t.id).reduce(0) { $0 + $1.omr })
        }
        let current = rows.first { r in
            let now = Date()
            return (r.trip.startsOn ?? .distantFuture) <= now.addingTimeInterval(86400 * 7) && (r.trip.endsOn ?? r.trip.startsOn ?? .distantPast) >= now.addingTimeInterval(-86400 * 3)
        } ?? rows.first
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PadHeader(title: "الرحلات", subtitle: "\(rows.count) رحلة") {
                    PadPrimary(title: "رحلة جديدة") {
                        Task {
                            let id: String? = await Nav.shared.presentForResult { (done: @escaping (String?) -> Void) in TripFormPage(done: done) }
                            if let id, !id.isEmpty { pushPage(TripDetailPage(tripId: id)) }
                        }
                    }
                }
                HStack(spacing: 14) {
                    PadStat(title: "قطع باقي تنشرى", value: "\(rows.reduce(0) { $0 + $1.toBuy })", note: "في كل الرحلات", dot: GH.blue)
                    PadStat(title: "مبيعات الرحلات", value: omr(rows.reduce(0) { $0 + $1.sales }), dot: GH.gold)
                    PadStat(title: "المصاريف", value: omr(rows.reduce(0) { $0 + $1.spent }), note: "طيران، فندق، مواصلات", dot: GH.red)
                    PadStat(title: "صافي الربح", value: omr(rows.reduce(0) { $0 + $1.profit }), dot: GH.green)
                }
                .frame(height: 118)
                if let c = current { hero(c) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                    ForEach(rows.filter { $0.id != current?.id }) { r in card(r) }
                }
                if rows.isEmpty {
                    PadCard { Text("ما في رحلات. سوّ رحلة واربط فيها الطلبات، وتطلع لك قائمة التسوّق وربح الرحلة.").font(.gh(14)).foregroundStyle(GH.secondary) }
                }
            }
            .padding(24)
        }
        .refreshable { await store.refresh() }
        .background(GH.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func dates(_ t: Trip) -> String {
        [t.destination, t.startsOn.map { dateStr($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    /// The trip happening now (or the latest), big and maroon.
    private func hero(_ r: Row) -> some View {
        Button { pushPage(TripDetailPage(tripId: r.trip.id)) } label: {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("الرحلة الحالية").font(.gh(13, .medium)).foregroundStyle(GH.goldLight)
                    Text(r.trip.name).font(.gh(28, .bold)).foregroundStyle(.white)
                    Text(dates(r.trip)).font(.gh(14)).foregroundStyle(.white.opacity(0.7))
                    ProgressView(value: r.bought).tint(GH.goldLight).frame(maxWidth: 320).padding(.top, 6)
                    Text("انشرى \(r.pieces - r.toBuy) من \(r.pieces) قطعة").font(.gh(12.5)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                heroStat("الطلبات", "\(r.orders)")
                heroStat("باقي تنشرى", "\(r.toBuy)")
                heroStat("المبيعات", omr(r.sales))
                heroStat("الربح", omr(r.profit))
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(GH.burgundyDeep))
            .shadow(color: GH.shadowColor, radius: 14, y: 6)
        }.buttonStyle(.plain)
    }

    private func heroStat(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.gh(12.5)).foregroundStyle(GH.goldLight)
            Text(v).font(.gh(20, .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(minWidth: 80, alignment: .leading)
    }

    private func card(_ r: Row) -> some View {
        Button { pushPage(TripDetailPage(tripId: r.trip.id)) } label: {
            PadCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "airplane").font(.system(size: 15, weight: .semibold)).foregroundStyle(GH.burgundy)
                            .frame(width: 36, height: 36).background(Circle().fill(GH.burgundy.opacity(0.09)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.trip.name).font(.gh(16, .semibold)).foregroundStyle(GH.label).lineLimit(1)
                            Text(dates(r.trip)).font(.gh(12)).foregroundStyle(GH.secondary).lineLimit(1)
                        }
                        Spacer()
                        if r.toBuy > 0 {
                            Text("\(r.toBuy) للشراء").font(.gh(11.5, .medium)).foregroundStyle(GH.blue)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(GH.blue.opacity(0.1)))
                        }
                    }
                    ProgressView(value: r.bought).tint(GH.burgundy)
                    HStack {
                        mini("الطلبات", "\(r.orders)")
                        mini("المبيعات", omr(r.sales))
                        mini("الربح", omr(r.profit), color: r.profit < 0 ? GH.red : GH.green)
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    private func mini(_ t: String, _ v: String, color: Color = GH.label) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.gh(11.5)).foregroundStyle(GH.secondary)
            Text(v).font(.gh(14, .semibold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
