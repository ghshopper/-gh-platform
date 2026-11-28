import SwiftUI
import UIKit

@main
struct GHAdminApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Appearance.apply()
    }

    var body: some Scene {
        WindowGroup {
            AuthGate()
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
                .tint(GH.burgundy)
                .font(.gh(16))
        }
    }
}

/// UIKit bars in the brand font and colours.
enum Appearance {
    static func apply() {
        let nav = UINavigationBarAppearance()
        nav.configureWithDefaultBackground()
        nav.backgroundColor = UIColor(GH.bar)
        nav.shadowColor = .clear
        nav.titleTextAttributes = [.font: UIFont.gh(17, .semibold), .foregroundColor: UIColor(GH.label)]
        nav.largeTitleTextAttributes = [.font: UIFont.gh(31, .bold), .foregroundColor: UIColor(GH.label)]
        let button = UIBarButtonItemAppearance()
        button.normal.titleTextAttributes = [.font: UIFont.gh(16.5), .foregroundColor: UIColor(GH.burgundy)]
        nav.buttonAppearance = button
        nav.backButtonAppearance = button
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = UIColor(GH.burgundy)

        let seg = UISegmentedControl.appearance()
        seg.setTitleTextAttributes([.font: UIFont.gh(14)], for: .normal)
        seg.setTitleTextAttributes([.font: UIFont.gh(14, .semibold)], for: .selected)
        UISwitch.appearance().onTintColor = UIColor(GH.burgundy)
    }
}

struct AuthGate: View {
    @ObservedObject private var api = Api.shared
    @ObservedObject private var store = Store.shared

    var body: some View {
        Group {
            if !api.restored {
                ZStack { GH.bg.ignoresSafeArea(); ProgressView() }
            } else if let s = api.session {
                LockGate {
                    if s.isDriver {
                        NavHost { DriverHome(name: s.name) }
                    } else {
                        AdminShell()
                    }
                }
                .id(s.token)
            } else {
                LoginPage()
                    .onAppear { if store.ready { store.clear() }; Nav.shared.popToRoot() }
            }
        }
        .onOpenURL { url in DeepLinks.shared.open(url) }
        .task {
            if DemoData.isOn {
                api.useDemoSession(role: DemoData.role)
                store.loadSnapshot(DemoData.bootstrap)
            } else {
                api.restore()
                await Rates.shared.load()
            }
        }
    }
}

/// Asks for Face ID before showing the app, when the lock is turned on.
struct LockGate<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var locked: Bool? = nil
    @Environment(\.scenePhase) private var phase
    /// Unlocked since the app last went to the background.
    @State private var unlocked = false

    var body: some View {
        ZStack {
            if locked != nil { content() }
            if locked == true {
                ZStack {
                    GH.bg.ignoresSafeArea()
                    VStack(spacing: 28) {
                        GHImage.logo.resizable().scaledToFit().frame(height: 110)
                        PrimaryButton("افتح بالـ Face ID", icon: "lock.open") { Task { await unlock() } }
                            .frame(width: 240)
                    }
                }
                .transition(.opacity)
            }
        }
        .task { await check() }
        .onChange(of: phase) { _, p in
            if p == .background {
                unlocked = false
                if AppLock.isEnabled { locked = true }
            } else if p == .active, locked == true {
                Task { await unlock() }
            }
        }
    }

    private func check() async {
        let on = AppLock.isEnabled && !unlocked && !DemoData.isOn
        locked = on
        if on { await unlock() }
    }

    private func unlock() async {
        if await AppLock.unlock() {
            unlocked = true
            withAnimation { locked = false }
        }
    }
}

/// Bottom tab bar (the old app's rounded white bar).
struct Tabs: View {
    @AppStorage("gh_tab") private var index = 0
    @ObservedObject private var store = Store.shared
    @ObservedObject private var links = DeepLinks.shared
    @ObservedObject private var api = Api.shared
    @Environment(\.horizontalSizeClass) private var sizeClass

    static let items: [(icon: String, selected: String, label: String)] = [
        ("sun.max", "sun.max.fill", "اليوم"),
        ("doc.text", "doc.text.fill", "الطلبات"),
        ("person.2", "person.2.fill", "العملاء"),
        ("airplane", "airplane", "الرحلات"),
        ("square.grid.2x2", "square.grid.2x2.fill", "المزيد"),
    ]
    private var items: [(icon: String, selected: String, label: String)] { Tabs.items }

    /// The tabs this staff role may open (orders → today, orders, trips; customers → customers).
    static func visible(_ a: StaffAccess) -> [Int] {
        items.indices.filter { i in
            switch i {
            case 0, 1: return a.can("orders")
            case 2: return a.can("customers") || a.can("orders")
            case 3: return a.full
            default: return true
            }
        }
    }
    private var visible: [Int] { Tabs.visible(api.access) }

    private var current: Int { visible.contains(index) ? index : (visible.first ?? 4) }

    var body: some View {
        Group {
            if sizeClass == .regular {
                // iPad: the side menu (AdminShell) replaces the bottom bar
                page
            } else {
                page.safeAreaInset(edge: .bottom, spacing: 0) { bar }
            }
        }
        .task {
            if !DemoData.isOn {
                // the saved snapshot goes on screen first (no wait for the network)
                if api.access.can("orders") { await store.loadCache() }
                await api.refreshAccess()
                if api.access.can("orders") {
                    await store.start()
                    ShoppingQueue.shared.start() // purchases saved offline in the boutique
                }
                await Push.shared.start()
            } else {
                DemoScreens.openIfAsked(tab: $index)
            }
        }
        .onChange(of: links.tab) { _, t in
            if let t {
                index = t
                DeepLinks.shared.tab = nil
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch current {
        case 0: if sizeClass == .regular { PadDashboard() } else { TodayPage() }
        case 1: if sizeClass == .regular { PadOrders() } else { OrdersPage() }
        case 2: CustomersPage()
        case 3: TripsPage()
        default: MorePage()
        }
    }

    /// Unread chats on the Today and More tabs.
    @ViewBuilder private func tabBadge(_ i: Int) -> some View {
        let n = store.chatsUnread
        if n > 0 && (i == 0 || i == 4) {
            Text(n > 99 ? "99+" : "\(n)")
                .font(.gh(10, .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                .background(Capsule().fill(GH.red))
                .offset(x: 14, y: -3)
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(visible, id: \.self) { i in
                Button {
                    Haptic.select()
                    index = i
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: i == current ? items[i].selected : items[i].icon)
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(i == current ? GH.burgundy : GH.secondary)
                            .frame(width: 56, height: 32)
                            .background(Capsule().fill(i == current ? GH.burgundy.opacity(0.086) : .clear))
                            .overlay(alignment: .top) { tabBadge(i) }
                        Text(items[i].label)
                            .font(.gh(11, i == current ? .semibold : .medium))
                            .foregroundStyle(i == current ? GH.burgundy : GH.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .animation(.easeOut(duration: 0.18), value: current)
            }
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(GH.tabBar)
                .shadow(color: GH.barShadow, radius: 12, y: -6)
                .ignoresSafeArea(edges: .bottom))
    }
}


/// The signed-in staff app. iPad (like Shopify): the side menu, the section's
/// list, and the opened page beside the list. iPhone: the bottom tabs.
struct AdminShell: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("gh_tab") private var index = 0
    @ObservedObject private var api = Api.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var nav = Nav.shared
    @State private var shortcut: String?

    var body: some View {
        if sizeClass == .regular {
            GeometryReader { g in
                let wide = g.size.width >= 1100
                let visible = Tabs.visible(api.access)
                let current = visible.contains(index) ? index : (visible.first ?? 4)
                HStack(spacing: 0) {
                    SideBar(items: Tabs.items, visible: visible, current: shortcut == nil ? current : -1, shortcut: shortcut,
                            badge: store.chatsUnread, compact: !wide) { i in
                        Haptic.select()
                        index = i
                        shortcut = nil
                        Nav.shared.popToRoot()
                    } open: { key in
                        Haptic.select()
                        shortcut = key
                        Nav.shared.popToRoot()
                        SideBar.open(key)
                    }
                    Rectangle().fill(GH.separator).frame(width: 0.5).ignoresSafeArea()
                    Group {
                        // home and orders use the whole width (dashboard and table); the rest
                        // keep their list beside the opened page
                        if current == 0 || current == 1 {
                            NavHost { Tabs() }
                        } else {
                            SplitNavHost(listWidth: wide ? 400 : 360) { Tabs() } empty: { SplitEmpty() }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .background(GH.bg.ignoresSafeArea())
                .onChange(of: nav.path.isEmpty) { _, empty in if empty { shortcut = nil } }
            }
        } else {
            NavHost { Tabs() }
        }
    }
}

/// iPad: the wide column before anything is opened.
private struct SplitEmpty: View {
    var body: some View {
        VStack(spacing: 14) {
            GHImage.logo.resizable().scaledToFit().frame(height: 90).opacity(0.9)
            Text("اختر طلب أو عميل من القائمة").font(.gh(17, .semibold)).foregroundStyle(GH.label)
            Text("يفتح هنا جنب القائمة").font(.gh(14)).foregroundStyle(GH.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GH.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// iPad: the main sections on the side, then shortcuts to the busiest pages.
private struct SideBar: View {
    let items: [(icon: String, selected: String, label: String)]
    let visible: [Int]
    let current: Int
    let shortcut: String?
    let badge: Int
    var compact = false
    let pick: (Int) -> Void
    let open: (String) -> Void
    @ObservedObject private var api = Api.shared
    @ObservedObject private var store = Store.shared

    /// Shortcuts (each only for staff allowed that part).
    private var shortcuts: [(key: String, icon: String, label: String, count: Int)] {
        var out: [(String, String, String, Int)] = []
        let a = api.access
        if a.can("customers") { out.append(("chats", "bubble.left.and.bubble.right", "المحادثات", store.chatsUnread)) }
        if a.can("orders") || a.full {
            out.append(("requests", "sparkles", "طلبات القطع", store.requests.filter { $0.isOpen }.count))
            out.append(("drivers", "car", "المناديب", 0))
            out.append(("shopping", "cart", "وضع التسوق", 0))
        }
        if a.can("products") { out.append(("products", "bag", "المنتجات", 0)) }
        if a.can("orders") || a.full { out.append(("summary", "chart.pie", "الأرباح", 0)) }
        return out
    }

    @MainActor static func open(_ key: String) {
        switch key {
        case "chats": pushPage(ChatsPage())
        case "requests": pushPage(RequestsPage())
        case "drivers": pushPage(DriversPage())
        case "shopping": pushPage(ShoppingModePage())
        case "products": pushPage(ProductsPage())
        case "summary": pushPage(SummaryPage())
        default: break
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if compact {
                    GHImage.logo.resizable().scaledToFit().frame(width: 40).frame(maxWidth: .infinity).padding(.vertical, 16)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GH SHOPPER").font(.gh(15, .semibold)).tracking(3).foregroundStyle(GH.gold)
                        Text(api.access.label ?? "لوحة الإدارة").font(.gh(13)).foregroundStyle(GH.secondary)
                    }
                    .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 14)
                }
                ForEach(visible, id: \.self) { i in
                    row(icon: i == current ? items[i].selected : items[i].icon, label: items[i].label, on: i == current,
                        count: (i == 0 || i == 4) ? badge : 0) { pick(i) }
                }
                if !shortcuts.isEmpty {
                    if compact {
                        Rectangle().fill(GH.separator).frame(height: 0.5).padding(.vertical, 8).padding(.horizontal, 10)
                    } else {
                        Text("اختصارات").font(.gh(12, .medium)).foregroundStyle(GH.secondary)
                            .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 4)
                    }
                    ForEach(shortcuts, id: \.key) { s in
                        row(icon: s.icon, label: s.label, on: shortcut == s.key, count: s.count) { open(s.key) }
                    }
                }
            }
            .padding(.horizontal, compact ? 6 : 10)
        }
        .frame(width: compact ? 76 : 250)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(GH.tabBar.ignoresSafeArea())
    }

    private func row(icon: String, label: String, on: Bool, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if compact {
                    VStack(spacing: 3) {
                        Image(systemName: icon).font(.system(size: 19))
                            .overlay(alignment: .topTrailing) { if count > 0 { Circle().fill(GH.red).frame(width: 8, height: 8).offset(x: 6, y: -2) } }
                        Text(label).font(.gh(10, on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                } else {
                    HStack(spacing: 12) {
                        Image(systemName: icon).font(.system(size: 18)).frame(width: 26)
                        Text(label).font(.gh(16, on ? .semibold : .regular))
                        Spacer(minLength: 0)
                        if count > 0 {
                            Text(count > 99 ? "99+" : "\(count)")
                                .font(.gh(11, .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).frame(minHeight: 18)
                                .background(Capsule().fill(GH.red))
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                }
            }
            .foregroundStyle(on ? GH.burgundy : GH.label)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? GH.burgundy.opacity(0.09) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - home-screen quick actions (long-press the app icon)

/// The four quick actions listed in Info.plist (project.yml → UIApplicationShortcutItems).
/// Opened only for a signed-in staff account allowed that part of the app; otherwise ignored.
@MainActor
final class QuickActions {
    static let shared = QuickActions()
    private init() {}

    static let newOrder = "app.ghshopper.new-order"
    static let transfer = "app.ghshopper.transfer"
    static let shopping = "app.ghshopper.shopping"
    static let search = "app.ghshopper.search"

    /// true when the action is one of ours (it is then opened as soon as the app is ready).
    @discardableResult
    func handle(_ type: String) -> Bool {
        guard [QuickActions.newOrder, QuickActions.transfer, QuickActions.shopping, QuickActions.search].contains(type) else { return false }
        Task { await open(type) }
        return true
    }

    private func open(_ type: String) async {
        // cold start: wait for the account and the first screen (like DeepLinks)
        var waited = 0
        while (!Api.shared.restored || Api.shared.session == nil) && waited < 60 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        guard let s = Api.shared.session, !s.isDriver else { return }
        try? await Task.sleep(nanoseconds: 350_000_000)
        let access = Api.shared.access
        let area = type == QuickActions.transfer ? "finance" : "orders"
        guard access.can(area) else { return }
        // the pages read the orders: give the saved snapshot / first load a moment
        waited = 0
        while !Store.shared.ready && waited < 30 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        // back to the tabs, but never throw away a form being filled in
        if Nav.shared.modals.isEmpty { Nav.shared.popToRoot() }
        switch type {
        case QuickActions.newOrder: presentForm(OrderFormPage())
        case QuickActions.transfer: pushPage(TransferPastePage())
        case QuickActions.shopping: pushPage(ShoppingModePage())
        case QuickActions.search: pushPage(SearchPage())
        default: break
        }
    }
}

/// SwiftUI apps get quick actions through the scene: this delegate is plugged in by
/// AppDelegate below (SwiftUI keeps managing the window).
final class GHSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Cold launch from a quick action.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let item = connectionOptions.shortcutItem else { return }
        MainActor.assumeIsolated { _ = QuickActions.shared.handle(item.type) }
    }

    /// The app was already running (in the background).
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let handled = MainActor.assumeIsolated { QuickActions.shared.handle(shortcutItem.type) }
        completionHandler(handled)
    }
}

extension AppDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = GHSceneDelegate.self
        return config
    }
}
