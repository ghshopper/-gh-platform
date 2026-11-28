import SwiftUI

enum OrderFilter: String, CaseIterable, Identifiable {
    case all, requested, purchased, arrived, outForDelivery, delivered, balance, website, gulf
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "الكل"
        case .requested: "بانتظار الشراء"
        case .purchased: "تم الشراء"
        case .arrived: "وصلت"
        case .outForDelivery: "خرجت للتوصيل"
        case .delivered: "تم التسليم"
        case .balance: "عليها مبلغ"
        case .website: "من الموقع"
        case .gulf: "شحن خليجي"
        }
    }
    func matches(_ o: Order) -> Bool {
        switch self {
        case .all: true
        case .requested: o.overallStatus == .requested
        case .purchased: o.overallStatus == .purchased
        case .arrived: o.overallStatus == .arrived
        case .outForDelivery: o.overallStatus == .outForDelivery
        case .delivered: o.overallStatus == .delivered
        case .balance: o.hasBalance
        case .website: o.fromStore
        case .gulf: o.deliveryMethod?.isGulf == true && o.overallStatus != .delivered && o.overallStatus != .cancelled
        }
    }
}

struct OrdersView: View {
    var body: some View {
        MasterDetail(emptyIcon: "doc.text", emptyText: "اختر طلب من القائمة") { OrdersList() }
    }
}

struct OrdersList: View {
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @State private var filter: OrderFilter = .all
    @State private var query = ""
    @State private var newOrder = false
    @State private var scanning = false

    private func matches(_ o: Order) -> Bool {
        let q = Fmt.normalizeDigits(query).lowercased()
        if q.isEmpty { return true }
        let hay = ([store.customerName(o), store.customer(o.customerId)?.phone ?? "", o.invoiceNo, "\(o.orderNo)", o.storeOrderNumber ?? ""]
            + o.items.map { "\($0.brand ?? "") \($0.name)" }).joined(separator: " ").lowercased()
        return hay.contains(q)
    }

    var body: some View {
        let list = store.orders.filter { filter.matches($0) && matches($0) }
        let filters = OrderFilter.allCases.filter { $0 != .gulf || store.orders.contains { $0.deliveryMethod?.isGulf == true } }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters) { f in Chip(label: f.label, selected: filter == f) { filter = f } }
                    }
                    .padding(.horizontal, 16)
                }
                Group {
                    if !store.ready {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    } else if store.orders.isEmpty {
                        EmptyState(icon: "doc.text", title: "ما في طلبات للحين", message: "أضف أول طلب وابدأ.")
                    } else if list.isEmpty {
                        EmptyState(icon: "magnifyingglass", title: "ما في نتائج")
                    } else {
                        Section_(header: "\(list.count) طلب") {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, o in
                                    if i > 0 { RowDivider() }
                                    RouteRow(route: .order(o.id)) { OrderRow(order: o) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
        }
        .refreshable { await store.refresh() }
        .searchable(text: $query, prompt: "بحث بالاسم أو الرقم أو القطعة أو الفاتورة")
        .ghPage()
        .navigationTitle("الطلبات")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button { scanning = true } label: { Image(systemName: "qrcode.viewfinder") } }
            ToolbarItem(placement: .topBarTrailing) { Button { newOrder = true } label: { Image(systemName: "plus.circle.fill") } }
        }
        .sheet(isPresented: $newOrder) { OrderFormView { id in open(.order(id)) } }
        .sheet(isPresented: $scanning) { ScannerView { o in open(.order(o.id)) } }
    }
}

/// One order in a list: customer, number, items, status and amounts.
struct OrderRow: View {
    @EnvironmentObject var store: Store
    let order: Order
    var showCustomer = true

    var body: some View {
        let o = order
        let st = o.overallStatus
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(showCustomer ? store.customerName(o) : o.invoiceNo).font(.ghHeadline).lineLimit(1)
                Spacer()
                Text(Fmt.omr(o.total)).font(.ghMoney)
            }
            Text(([showCustomer ? o.invoiceNo : Fmt.date(o.createdAt)] + (o.fromStore ? [o.sourceLabel] : [])
                  + [o.activeItems.prefix(2).map(\.title).joined(separator: "، ") + (o.activeItems.count > 2 ? " +\(o.activeItems.count - 2)" : "")])
                .joined(separator: " · "))
                .font(.ghSub).foregroundStyle(GH.secondary).lineLimit(1)
            HStack(spacing: 6) {
                StatusBadge(status: st)
                if o.paidOnline { Badge("مدفوع أونلاين", color: GH.green) }
                if let ds = o.driverStatus, ds != .delivered { Badge(ds.label, color: ds.color) }
                if o.deliveryMethod?.isGulf == true { Badge("خليجي", color: GH.teal) }
                Spacer()
                if o.hasBalance {
                    Text("باقي \(Fmt.omr(o.remaining))").font(.ghSmall).foregroundStyle(GH.red)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
