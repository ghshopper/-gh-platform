import Foundation
import SwiftUI

/// Single source of truth. Everything comes in one request (`/ps/bootstrap`),
/// is kept in memory and cached on the device so screens open instantly;
/// after each change the data is refreshed and views update.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var orders: [Order] = []
    @Published var customers: [Customer] = []
    @Published var trips: [Trip] = []
    @Published var expenses: [TripExpense] = []
    @Published var invoices: [PurchaseInvoice] = []
    @Published var drivers: [Driver] = []
    @Published var requests: [PieceRequest] = []
    @Published var settings = BusinessSettings()

    @Published var ready = false
    @Published var syncing = false
    @Published var lastError: String?

    private var customerById: [String: Customer] = [:]
    private var tripById: [String: Trip] = [:]
    private var orderById: [String: Order] = [:]
    private var signed: [String: String] = [:]

    private var api: Api { Api.shared }
    private var cacheFile: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let safe = api.cacheKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "x"
        return dir.appendingPathComponent("gh_cache_v3_\(safe).json")
    }

    private init() {}

    // MARK: loading

    func start() async {
        if let data = try? Data(contentsOf: cacheFile), let raw = try? JSONSerialization.jsonObject(with: data) {
            apply(J(raw))
            ready = true
        }
        await refresh()
    }

    func refresh() async {
        syncing = true
        defer { syncing = false }
        do {
            let raw = try await api.get("/ps/bootstrap")
            apply(J(raw))
            lastError = nil
            ready = true
            if let raw, let data = try? JSONSerialization.data(withJSONObject: raw) {
                try? data.write(to: cacheFile)
            }
        } catch {
            lastError = error.localizedDescription
            ready = true
        }
    }

    private func apply(_ j: J) {
        orders = j["orders"].array.map(Order.init)
        customers = j["customers"].array.map(Customer.init)
        trips = j["trips"].array.map(Trip.init)
        expenses = j["expenses"].array.map(TripExpense.init)
        invoices = j["invoices"].array.map(PurchaseInvoice.init)
        drivers = j["drivers"].array.map(Driver.init)
        requests = j["requests"].array.map(PieceRequest.init)
        settings = j["settings"].dict != nil ? BusinessSettings(j["settings"]) : BusinessSettings()
        customerById = Dictionary(customers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        tripById = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        orderById = Dictionary(orders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func clear() {
        orders = []; customers = []; trips = []; expenses = []; invoices = []; drivers = []; requests = []
        settings = BusinessSettings()
        customerById = [:]; tripById = [:]; orderById = [:]; signed = [:]
        ready = false
    }

    // MARK: lookups

    func customer(_ id: String?) -> Customer? { id.flatMap { customerById[$0] } }
    func trip(_ id: String?) -> Trip? { id.flatMap { tripById[$0] } }
    func order(_ id: String?) -> Order? { id.flatMap { orderById[$0] } }
    func driver(_ id: String?) -> Driver? { drivers.first { $0.id == id } }
    func customerName(_ o: Order) -> String { customer(o.customerId)?.name ?? "—" }
    func ordersOf(customer id: String) -> [Order] { orders.filter { $0.customerId == id } }
    func ordersOf(trip id: String) -> [Order] { orders.filter { $0.tripId == id } }
    func expensesOf(trip id: String) -> [TripExpense] { expenses.filter { $0.tripId == id } }
    func orderBy(token: String) -> Order? { orders.first { $0.trackingToken == token } }

    /// Orders handed to a driver and not yet delivered.
    var withDrivers: [Order] { orders.filter { $0.driverId != nil && $0.driverStatus != .delivered } }

    /// Every active item with its order.
    var allItems: [(order: Order, item: OrderItem)] {
        orders.flatMap { o in o.activeItems.map { (o, $0) } }
    }

    // MARK: writes

    /// Runs a write, then refreshes everything.
    @discardableResult
    private func write<T>(_ action: () async throws -> T) async throws -> T {
        let r = try await action()
        await refresh()
        return r
    }

    // customers

    @discardableResult
    func saveCustomer(id: String?, name: String, phone: String?, city: String?, address: String?, notes: String?, isMale: Bool) async throws -> Customer {
        try await write {
            let data: [String: Any?] = ["name": name, "phone": phone, "city": city, "address": address, "notes": notes, "gender": isMale ? "m" : "f"]
            let res: Any?
            if id == nil { res = try await api.post("/ps/customers", data) } else { res = try await api.put("/ps/customers/\(id!)", data) }
            return Customer(J(res)["customer"])
        }
    }

    func deleteCustomer(_ id: String) async throws { try await write { try await api.delete("/ps/customers/\(id)") } }

    func customerPortalLink(_ id: String, reset: Bool = false) async throws -> String {
        J(try await api.post("/ps/customers/\(id)/portal-link\(reset ? "?reset=1" : "")"))["url"].str
    }

    func orderPayLink(_ id: String, reset: Bool = false) async throws -> String {
        J(try await api.post("/ps/orders/\(id)/pay-link\(reset ? "?reset=1" : "")"))["url"].str
    }

    // requests

    func convertRequest(_ id: String, _ data: [String: Any?]) async throws -> (orderId: String, payUrl: String) {
        try await write {
            let r = J(try await api.post("/ps/requests/\(id)/convert", data))
            return (r["order_id"].str, r["pay_url"].str)
        }
    }

    func setRequestStatus(_ id: String, _ status: String) async throws {
        try await write { try await api.put("/ps/requests/\(id)", ["status": status]) }
    }

    // orders

    func createOrder(customerId: String, tripId: String?, deliveryFee: Double, deliveryMethod: String?, notes: String?,
                     items: [[String: Any?]], deposit: Double, depositMethod: String?) async throws -> String {
        try await write {
            let r = try await api.post("/ps/orders", [
                "customer_id": customerId, "trip_id": tripId, "delivery_fee": deliveryFee, "delivery_method": deliveryMethod,
                "notes": notes, "items": items.map { $0.mapValues { $0 ?? NSNull() } }, "deposit": deposit, "deposit_method": depositMethod,
            ])
            return J(r)["id"].str
        }
    }

    /// [data] may contain trip_id, delivery_fee, notes, delivery_method…
    func updateOrder(_ id: String, _ data: [String: Any?]) async throws {
        let o = order(id)
        var body: [String: Any?] = ["trip_id": o?.tripId, "notes": o?.notes]
        data.forEach { body[$0.key] = $0.value }
        try await write { try await api.put("/ps/orders/\(id)", body) }
    }

    func markShipped(_ orderId: String, from: String? = nil) async throws {
        var b: [String: Any?] = [:]
        if let from { b["note"] = from }
        try await write { try await api.post("/ps/orders/\(orderId)/shipped", b) }
    }

    func markLabelPrinted(_ orderId: String) async throws {
        if order(orderId)?.labelPrintedAt != nil { return }
        try await write { try await api.post("/ps/orders/\(orderId)/label") }
    }

    func deleteOrder(_ id: String) async throws { try await write { try await api.delete("/ps/orders/\(id)") } }

    // items

    func saveItem(id: String?, orderId: String, name: String, brand: String?, details: String?, price: Double, pricing: [String: Any?] = [:]) async throws {
        var data: [String: Any?] = ["order_id": orderId, "name": name, "brand": brand, "details": details, "price": price]
        pricing.forEach { data[$0.key] = $0.value }
        try await write {
            if let id { try await api.put("/ps/items/\(id)", data) } else { try await api.post("/ps/items", data) }
        }
    }

    func deleteItem(_ id: String) async throws { try await write { try await api.delete("/ps/items/\(id)") } }

    func setItemsStatus(_ items: [OrderItem], _ status: ItemStatus) async throws {
        try await write { try await api.post("/ps/items/status", ["ids": items.map(\.id), "status": status.key]) }
    }

    func recordPurchase(_ item: OrderItem, place: PurchasePlace, price: Double, currency: String, rate: Double) async throws {
        try await write {
            try await api.put("/ps/items/\(item.id)/purchase", [
                "place": place.key, "price": price, "currency": currency, "rate": rate, "tax_free_pct": place.taxFreePct,
            ])
        }
    }

    func savePlan(_ item: OrderItem, store: String?, place: PurchasePlace?, cost: Double?, currency: String?, rate: Double?) async throws {
        let row: [String: Any] = [
            "id": item.id, "store": store ?? "", "place": place?.key ?? NSNull(), "cost": cost ?? NSNull(),
            "currency": cost == nil ? NSNull() : (currency ?? NSNull()), "rate": cost == nil ? NSNull() : (rate ?? NSNull()),
        ]
        try await write { try await api.post("/ps/items/plan", ["items": [row]]) }
    }

    func setTaxFreeReceived(_ itemId: String, _ received: Bool) async throws {
        try await write { try await api.put("/ps/items/\(itemId)/tax-free", ["received": received]) }
    }

    // photos

    func uploadItemPhoto(_ item: OrderItem, kind: String, data: Data) async throws {
        try await write {
            let r = J(try await api.upload("/ps/items/\(item.id)/photo", field: "file", data: data, fields: ["kind": kind]))
            if let p = r["path"].string, let u = r["url"].string { signed[p] = u }
        }
    }

    func removeItemPhoto(_ item: OrderItem, kind: String) async throws {
        try await write { try await api.delete("/ps/items/\(item.id)/photo", ["kind": kind]) }
    }

    /// A temporary link (24 h) to show a private photo.
    func photoUrl(_ path: String) async throws -> String {
        if let c = signed[path] { return c }
        let url = J(try await api.post("/ps/files/url", ["path": path]))["url"].str
        signed[path] = url
        return url
    }

    // drivers

    func createDriver(name: String, phone: String, password: String) async throws {
        try await write { try await api.post("/ps/drivers", ["name": name, "phone": phone, "password": password]) }
    }
    func setDriverPassword(_ id: String, _ password: String) async throws { try await api.put("/ps/drivers/\(id)", ["password": password]) }
    func deleteDriver(_ id: String) async throws { try await write { try await api.delete("/ps/drivers/\(id)") } }
    func saveDriver(_ id: String, name: String? = nil, active: Bool? = nil) async throws {
        var b: [String: Any?] = [:]
        if let name { b["name"] = name }
        if let active { b["active"] = active }
        try await write { try await api.put("/ps/drivers/\(id)", b) }
    }

    func setDelivery(_ o: Order, driverId: String?, address: String? = nil, collect: Bool? = nil, note: String? = nil) async throws {
        try await write {
            try await api.put("/ps/orders/\(o.id)/delivery", ["driver_id": driverId, "address": address, "collect": collect, "note": note])
        }
    }

    // payments

    func addPayment(_ orderId: String, amount: Double, method: String?, paidOn: Date = Date(), note: String?) async throws {
        try await write {
            try await api.post("/ps/payments", ["order_id": orderId, "amount": amount, "method": method, "paid_on": Fmt.day(paidOn), "note": note])
        }
    }
    func deletePayment(_ id: String) async throws { try await write { try await api.delete("/ps/payments/\(id)") } }

    // trips

    @discardableResult
    func saveTrip(id: String?, name: String, destination: String?, startsOn: Date?, endsOn: Date?, notes: String?) async throws -> String {
        try await write {
            let d: [String: Any?] = ["name": name, "destination": destination, "starts_on": startsOn.map(Fmt.day), "ends_on": endsOn.map(Fmt.day), "notes": notes]
            let r: Any?
            if id == nil { r = try await api.post("/ps/trips", d) } else { r = try await api.put("/ps/trips/\(id!)", d) }
            return J(r)["id"].str
        }
    }
    func deleteTrip(_ id: String) async throws { try await write { try await api.delete("/ps/trips/\(id)") } }

    func addExpense(tripId: String?, title: String, amount: Double, currency: String, rate: Double, spentOn: Date = Date()) async throws {
        try await write {
            try await api.post("/ps/expenses", ["trip_id": tripId, "title": title, "amount": amount, "currency": currency, "exchange_rate": rate, "spent_on": Fmt.day(spentOn)])
        }
    }
    func deleteExpense(_ id: String) async throws { try await write { try await api.delete("/ps/expenses/\(id)") } }

    // purchase invoices

    @discardableResult
    func savePurchaseInvoice(id: String?, store: String, invoiceNo: String?, purchasedOn: Date, country: String?, currency: String,
                             rate: Double, totalAmount: Double, notes: String?, link: [(OrderItem, Double)]) async throws -> String {
        try await write {
            let d: [String: Any?] = [
                "store": store, "invoice_no": invoiceNo, "purchased_on": Fmt.day(purchasedOn), "country": country, "currency": currency,
                "exchange_rate": rate, "total_amount": totalAmount, "notes": notes,
                "link": link.map { ["item_id": $0.0.id, "cost": $0.1] },
            ]
            let r: Any?
            if id == nil { r = try await api.post("/ps/purchase-invoices", d) } else { r = try await api.put("/ps/purchase-invoices/\(id!)", d) }
            return J(r)["id"].str
        }
    }
    func deletePurchaseInvoice(_ id: String) async throws { try await write { try await api.delete("/ps/purchase-invoices/\(id)") } }
    func unlinkItem(_ itemId: String) async throws { try await write { try await api.put("/ps/items/\(itemId)/unlink") } }

    // settings

    func saveSettings(_ data: [String: Any?]) async throws { try await write { try await api.put("/ps/settings", data) } }
}
