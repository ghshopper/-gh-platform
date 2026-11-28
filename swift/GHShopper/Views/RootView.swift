import SwiftUI

/// Places a list row can open.
enum Route: Hashable {
    case order(String)
    case customer(String)
    case trip(String)
    case driver(String)
    case request(String)
    case invoice(String)
    case search(today: Bool)
    case page(AppSection)
}

/// Opens a route: pushes on iPhone, shows beside the list on iPad.
struct OpenRouteKey: EnvironmentKey {
    static let defaultValue: (Route) -> Void = { _ in }
}

extension EnvironmentValues {
    var openRoute: (Route) -> Void {
        get { self[OpenRouteKey.self] }
        set { self[OpenRouteKey.self] = newValue }
    }
}

/// Main areas of the app (iPad sidebar / iPhone tabs + "More").
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case today, orders, customers, products, trips, purchases, requests, drivers, gulf, summary, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "اليوم"
        case .orders: "الطلبات"
        case .customers: "العملاء"
        case .products: "المنتجات"
        case .trips: "الرحلات"
        case .purchases: "فواتير الشراء"
        case .requests: "طلبات القطع"
        case .drivers: "المناديب"
        case .gulf: "شحن الخليج"
        case .summary: "الأرباح"
        case .settings: "الإعدادات"
        }
    }

    var icon: String {
        switch self {
        case .today: "sun.max"
        case .orders: "doc.text"
        case .customers: "person.2"
        case .products: "bag"
        case .trips: "airplane"
        case .purchases: "receipt"
        case .requests: "sparkles"
        case .drivers: "car"
        case .gulf: "shippingbox"
        case .summary: "chart.pie"
        case .settings: "gearshape"
        }
    }

    /// Sidebar groups on iPad.
    static let groups: [(String, [AppSection])] = [
        ("", [.today, .orders, .customers, .products]),
        ("الشراء", [.trips, .purchases, .requests]),
        ("التوصيل", [.drivers, .gulf]),
        ("البزنس", [.summary, .settings]),
    ]

    /// Areas that show a list with the selected item beside it on iPad.
    var isMasterDetail: Bool { [.orders, .customers, .trips, .drivers, .requests, .purchases].contains(self) }

    /// Tabs on iPhone (the rest live under "المزيد").
    static let tabs: [AppSection] = [.today, .orders, .customers, .trips]
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var size
    @EnvironmentObject var store: Store
    @ObservedObject private var push = Push.shared

    var body: some View {
        Group {
            if size == .regular { PadRoot() } else { PhoneRoot() }
        }
        .task {
            await store.start()
            await Rates.shared.load()
        }
        .task { await Push.shared.start() }
        .sheet(item: $push.pending) { p in
            PhoneStack {
                RouteView(route: p.route)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { push.pending = nil } } }
            }
        }
    }
}

// MARK: - iPhone: tab bar

struct PhoneRoot: View {
    @State private var tab: String = AppSection.today.rawValue

    var body: some View {
        TabView(selection: $tab) {
            ForEach(AppSection.tabs) { s in
                PhoneStack { SectionScreen(section: s) }
                    .tabItem { Label(s.title, systemImage: s.icon) }
                    .tag(s.rawValue)
            }
            PhoneStack { MoreView() }
                .tabItem { Label("المزيد", systemImage: "square.grid.2x2") }
                .tag("more")
        }
    }
}

/// A navigation stack where rows push their detail page.
struct PhoneStack<Root: View>: View {
    @ViewBuilder var root: Root
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .environment(\.openRoute, { path.append($0) })
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .order(let id): OrderDetailView(orderId: id)
        case .customer(let id): CustomerDetailView(customerId: id)
        case .trip(let id): TripDetailView(tripId: id)
        case .driver(let id): DriverDetailView(driverId: id)
        case .request(let id): RequestDetailView(requestId: id)
        case .invoice(let id): PurchaseInvoiceView(invoiceId: id)
        case .search(let today): SearchView(todayOnly: today)
        case .page(let s): SectionScreen(section: s)
        }
    }
}

// MARK: - iPad: sidebar + split views (like Shopify)

struct PadRoot: View {
    @State private var section: AppSection? = .today
    @State private var visibility: NavigationSplitViewVisibility = .all
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $section) {
                ForEach(AppSection.groups, id: \.0) { group in
                    Section {
                        ForEach(group.1) { s in
                            Label { Text(s.title).font(.ghBody) } icon: { Image(systemName: s.icon) }
                                .badge(badge(for: s))
                                .tag(s)
                        }
                    } header: {
                        if !group.0.isEmpty { Text(group.0).font(.ghSmall) }
                    }
                }
            }
            .navigationTitle("GH Shopper")
            .safeAreaInset(edge: .bottom) { SyncFooter() }
            .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
        } detail: {
            let s = section ?? .today
            Group {
                if s.isMasterDetail { SectionScreen(section: s) } else { PhoneStack { SectionScreen(section: s) } }
            }
            .id(s)
        }
        .navigationSplitViewStyle(.balanced)
    }

    private func badge(for s: AppSection) -> Int {
        switch s {
        case .requests: store.requests.filter { $0.status == "pending" }.count
        case .orders: store.orders.filter { $0.fromStore && $0.overallStatus == .requested }.count
        default: 0
        }
    }
}

struct SyncFooter: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack(spacing: 6) {
            if store.syncing { ProgressView().controlSize(.mini) }
            Text(store.syncing ? "يحدّث…" : (store.lastError ?? "محدّث")).font(.ghSmall)
                .foregroundStyle(store.lastError == nil ? GH.secondary : GH.red).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

/// The screen for one main area.
struct SectionScreen: View {
    let section: AppSection
    var body: some View {
        switch section {
        case .today: TodayView()
        case .orders: OrdersView()
        case .customers: CustomersView()
        case .products: ProductsView()
        case .trips: TripsView()
        case .purchases: PurchasesView()
        case .requests: RequestsView()
        case .drivers: DriversView()
        case .gulf: GulfShippingView()
        case .summary: SummaryView()
        case .settings: SettingsView()
        }
    }
}

/// iPhone "More" tab: everything that isn't a tab.
struct MoreView: View {
    @Environment(\.openRoute) private var open
    var body: some View {
        List {
            ForEach(AppSection.groups, id: \.0) { g in
                let items = g.1.filter { !AppSection.tabs.contains($0) }
                if !items.isEmpty {
                    Section(g.0) {
                        ForEach(items) { s in
                            Button { open(.page(s)) } label: {
                                Label { Text(s.title).foregroundStyle(GH.label) } icon: { Image(systemName: s.icon).foregroundStyle(GH.burgundy) }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("المزيد")
        .ghPage()
    }
}

// MARK: - iPad list + detail inside one area

/// On iPad shows the list and the selected item side by side; on iPhone just the list.
struct MasterDetail<List_: View>: View {
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.openRoute) private var outerOpen
    @State private var selected: Route?
    var emptyIcon = "doc.text"
    var emptyText = "اختر من القائمة"
    @ViewBuilder var list: List_

    var body: some View {
        if size == .regular {
            HStack(spacing: 0) {
                NavigationStack { list }
                    .frame(width: 400)
                    .environment(\.openRoute, { selected = $0 })
                    .environment(\.selectedRoute, selected)
                Divider()
                Group {
                    if let selected {
                        PhoneStack { RouteView(route: selected) }.id(selected)
                    } else {
                        EmptyState(icon: emptyIcon, title: emptyText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(GH.bg)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            list
        }
    }
}

struct SelectedRouteKey: EnvironmentKey { static let defaultValue: Route? = nil }
extension EnvironmentValues {
    var selectedRoute: Route? {
        get { self[SelectedRouteKey.self] }
        set { self[SelectedRouteKey.self] = newValue }
    }
}

/// A tappable row that opens a route and highlights when selected on iPad.
struct RouteRow<Content: View>: View {
    let route: Route
    @ViewBuilder var content: Content
    @Environment(\.openRoute) private var open
    @Environment(\.selectedRoute) private var selected

    var body: some View {
        Button { open(route) } label: { content }
            .buttonStyle(.plain)
            .background(selected == route ? GH.burgundy.opacity(0.08) : .clear)
    }
}
