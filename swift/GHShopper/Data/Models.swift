import Foundation
import SwiftUI

/// GH-MM-DD-NNN: month and day the order was created, then its number.
func invoiceNumber(_ orderNo: Int, _ createdAt: Date?) -> String {
    let c = Calendar.current.dateComponents([.month, .day], from: createdAt ?? Date())
    let n = String(format: "%03d", orderNo)
    return "GH-\(Fmt.two(c.month ?? 1))-\(Fmt.two(c.day ?? 1))-\(n)"
}

// MARK: - Customers

struct Customer: Identifiable, Hashable {
    let id: String
    var name: String
    var phone: String?
    var city: String?
    var address: String?
    var notes: String?
    var isMale = false
    var loyaltyPoints = 0
    var loyaltyTier: String?

    var firstName: String { name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? "" }

    init(_ j: J) {
        id = j["id"].str
        name = j["name"].str
        phone = j["phone"].string
        city = j["city"].string
        address = j["address"].string
        notes = j["notes"].string
        isMale = j["gender"].string == "m"
        loyaltyPoints = j["loyalty_points"].int ?? 0
        loyaltyTier = j["loyalty_tier"].string
    }
}

// MARK: - Settings

struct EtaRule: Hashable {
    var min: Int
    var max: Int
    var workDays = true

    static let origins: [(String, String)] = [("dubai", "من دبي"), ("europe", "من أوروبا"), ("oman", "متوفر في عُمان")]
    static let defaults: [String: EtaRule] = [
        "oman": EtaRule(min: 1, max: 2), "dubai": EtaRule(min: 4, max: 4), "europe": EtaRule(min: 7, max: 12, workDays: false),
    ]

    static func parse(_ j: J) -> [String: EtaRule] {
        var out = defaults
        for (k, d) in defaults {
            let v = j[k]
            if v.dict != nil {
                let mn = v["min"].int ?? d.min
                let mx = v["max"].int ?? d.max
                out[k] = EtaRule(min: mn, max: Swift.max(mn, mx), workDays: v["unit"].string != "days")
            }
        }
        return out
    }

    var json: [String: Any] { ["min": min, "max": max, "unit": workDays ? "work" : "days"] }

    var label: String {
        let n = min == max ? "\(max)" : "\(min)–\(max)"
        if workDays { return max == 1 ? "يوم عمل" : "\(n) أيام عمل" }
        return max == 1 ? "يوم" : "\(n) \(max <= 10 ? "أيام" : "يوم")"
    }
}

struct BusinessSettings {
    var companyName, companyNameEn, crNumber, taxNumber, phone, instagram, address, bankDetails, invoiceNote: String?
    var deliveryHomeFee: Double = 2
    var deliveryOfficeFee: Double = 1
    var eta: [String: EtaRule] = EtaRule.defaults

    init() {}
    init(_ j: J) {
        companyName = j["company_name"].string
        companyNameEn = j["company_name_en"].string
        crNumber = j["cr_number"].string
        taxNumber = j["tax_number"].string
        phone = j["phone"].string
        instagram = j["instagram"].string
        address = j["address"].string
        bankDetails = j["bank_details"].string
        invoiceNote = j["invoice_note"].string
        deliveryHomeFee = j["delivery_home_fee"].double ?? 2
        deliveryOfficeFee = j["delivery_office_fee"].double ?? 1
        eta = EtaRule.parse(j["delivery_eta"])
    }

    func fee(for m: DeliveryMethod?) -> Double {
        guard let m else { return 0 }
        return (m == .office || m.toBranch) ? deliveryOfficeFee : deliveryHomeFee
    }
}

// MARK: - Delivery

enum Carrier: CaseIterable {
    case own, nool, genacom, dhl
    var label: String {
        switch self {
            case .own: "مندوبنا"
            case .nool: "نول"
            case .genacom: "جيناكم"
            case .dhl: "DHL"
        }
    }
}

enum DeliveryMethod: String, CaseIterable, Identifiable {
    case home, office, nool
    case noolOffice = "nool_office"
    case genacom
    case genacomOffice = "genacom_office"
    case gccGenacom = "gcc_genacom"
    case gccDhl = "gcc_dhl"

    var id: String { rawValue }
    var key: String { rawValue }

    static func of(_ c: Carrier, branch: Bool) -> DeliveryMethod {
        switch c {
        case .own: .home
        case .nool: branch ? .noolOffice : .nool
        case .genacom: branch ? .genacomOffice : .genacom
        case .dhl: .gccDhl
        }
    }

    var carrier: Carrier {
        switch self {
        case .nool, .noolOffice: .nool
        case .genacom, .genacomOffice, .gccGenacom: .genacom
        case .gccDhl: .dhl
        default: .own
        }
    }
    var isGulf: Bool { self == .gccGenacom || self == .gccDhl }
    var toBranch: Bool { self == .noolOffice || self == .genacomOffice }
    var isCourier: Bool { carrier != .own }
    var label: String {
        switch self {
        case .home: "مندوبنا · للبيت"
        case .office: "إلى المكتب"
        case .nool: "نول · للبيت"
        case .noolOffice: "نول · من الفرع"
        case .genacom: "جيناكم · للبيت"
        case .genacomOffice: "جيناكم · من الفرع"
        case .gccGenacom: "جيناكم · شحن خليجي"
        case .gccDhl: "DHL · شحن خليجي"
        }
    }
}

// MARK: - Trips

struct Trip: Identifiable, Hashable {
    let id: String
    var name: String
    var destination: String?
    var startsOn: Date?
    var endsOn: Date?
    var notes: String?

    init(_ j: J) {
        id = j["id"].str
        name = j["name"].str
        destination = j["destination"].string
        startsOn = j["starts_on"].date
        endsOn = j["ends_on"].date
        notes = j["notes"].string
    }
}

struct TripExpense: Identifiable, Hashable {
    let id: String
    var tripId: String?
    var title: String
    var amount: Double
    var currency: String
    var rate: Double
    var spentOn: Date?
    var omr: Double { amount * rate }

    init(_ j: J) {
        id = j["id"].str
        tripId = j["trip_id"].string
        title = j["title"].str
        amount = j["amount"].num
        currency = j["currency"].string ?? "OMR"
        rate = j["exchange_rate"].num
        spentOn = j["spent_on"].date
    }
}

// MARK: - Items

enum ItemStatus: String, CaseIterable, Comparable {
    case requested, purchased, arrived
    case outForDelivery = "out_for_delivery"
    case delivered, cancelled

    var key: String { rawValue }
    var index: Int { ItemStatus.allCases.firstIndex(of: self)! }
    static func < (a: ItemStatus, b: ItemStatus) -> Bool { a.index < b.index }
    static func from(_ s: String?) -> ItemStatus { ItemStatus(rawValue: s ?? "") ?? .requested }

    var label: String {
        switch self {
        case .requested: "بانتظار الشراء"
        case .purchased: "تم الشراء"
        case .arrived: "وصلت مسقط"
        case .outForDelivery: "خرجت للتوصيل"
        case .delivered: "تم التسليم"
        case .cancelled: "ملغية"
        }
    }
    var color: Color {
        switch self {
        case .requested: GH.statusRequested
        case .purchased: GH.statusPurchased
        case .arrived: GH.statusArrived
        case .outForDelivery: GH.teal
        case .delivered: GH.statusDelivered
        case .cancelled: .gray
        }
    }
    var next: ItemStatus? {
        switch self {
        case .requested: .purchased
        case .purchased: .arrived
        case .arrived: .outForDelivery
        case .outForDelivery: .delivered
        default: nil
        }
    }
    var actionLabel: String {
        switch self {
        case .requested: "رجّعها بانتظار الشراء"
        case .purchased: "اشتريتها"
        case .arrived: "وصلت مسقط"
        case .outForDelivery: "طلعت للتوصيل"
        case .delivered: "سلّمتها"
        case .cancelled: "إلغاء القطعة"
        }
    }
    var icon: String {
        switch self {
        case .requested: "clock"
        case .purchased: "bag.fill"
        case .arrived: "airplane"
        case .outForDelivery: "car.fill"
        case .delivered: "checkmark.seal.fill"
        case .cancelled: "xmark.circle"
        }
    }
}

enum PurchasePlace: String, CaseIterable, Identifiable {
    case boutiqueEu = "boutique_eu", airport, dubai, other
    var id: String { rawValue }
    var key: String { rawValue }
    var label: String {
        switch self {
            case .boutiqueEu: "بوتيك أوروبا"
            case .airport: "مطار"
            case .dubai: "دبي"
            case .other: "مكان ثاني"
        }
    }
    var currency: String { self == .dubai ? "AED" : "EUR" }
    var taxFreePct: Double {
        switch self {
            case .boutiqueEu: 12
            case .dubai: 4
            default: 0
        }
    }
}

struct OrderItem: Identifiable, Hashable {
    let id: String
    var orderId: String
    var name: String
    var brand: String?
    var details: String?
    var price: Double
    var status: ItemStatus
    var purchaseInvoiceId: String?
    var costAmount: Double?
    var costCurrency: String?
    var costRate: Double?
    var purchasePlace: PurchasePlace?
    var taxFreePct: Double?
    var taxFreeReceived = false
    var listPrice: Double?
    var listCurrency: String?
    var planPlace: PurchasePlace?
    var planStore: String?
    var estCost: Double?
    var estCurrency: String?
    var estRate: Double?
    var commissionPct: Double?
    var photoPath: String?
    var receiptPath: String?
    var purchasedAt, arrivedAt, deliveredAt, createdAt: Date?

    var title: String { brand.map { "\($0) · \(name)" } ?? name }
    var costOmr: Double? { (costAmount != nil && costRate != nil) ? costAmount! * costRate! : nil }
    var taxFreeAmount: Double {
        let pct = taxFreePct ?? 0
        guard let c = costAmount, pct > 0 else { return 0 }
        return c * pct / 100
    }
    var hasTaxFree: Bool { taxFreeAmount > 0 }
    var hasPlan: Bool { planStore != nil || planPlace != nil || estCost != nil }

    /// Planned estimate, else the boutique price from the quote.
    var estimate: (amount: Double, currency: String, fromList: Bool)? {
        if let e = estCost, e > 0, let c = estCurrency { return (e, c, false) }
        if let l = listPrice, l > 0, let c = listCurrency { return (l, c, true) }
        return nil
    }

    init(_ j: J) {
        id = j["id"].str
        orderId = j["order_id"].str
        name = j["name"].str
        brand = j["brand"].string
        details = j["details"].string
        price = j["price"].num
        status = ItemStatus.from(j["status"].string)
        purchaseInvoiceId = j["purchase_invoice_id"].string
        costAmount = j["cost_amount"].double
        costCurrency = j["cost_currency"].string
        costRate = j["cost_rate"].double
        purchasePlace = PurchasePlace(rawValue: j["purchase_place"].str)
        taxFreePct = j["tax_free_pct"].double
        taxFreeReceived = j["tax_free_received"].bool
        listPrice = j["list_price"].double
        listCurrency = j["list_currency"].string
        planPlace = PurchasePlace(rawValue: j["plan_place"].str)
        planStore = j["plan_store"].string
        estCost = j["est_cost"].double
        estCurrency = j["est_currency"].string
        estRate = j["est_rate"].double
        commissionPct = j["commission_pct"].double
        photoPath = j["photo_path"].string
        receiptPath = j["receipt_path"].string
        purchasedAt = j["purchased_at"].date
        arrivedAt = j["arrived_at"].date
        deliveredAt = j["delivered_at"].date
        createdAt = j["created_at"].date
    }

    static func == (a: OrderItem, b: OrderItem) -> Bool { a.id == b.id && a.status == b.status && a.price == b.price }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - Payments

struct Payment: Identifiable, Hashable {
    let id: String
    var orderId: String
    var amount: Double
    var method: String?
    var paidOn: Date?
    var note: String?

    init(_ j: J) {
        id = j["id"].str
        orderId = j["order_id"].str
        amount = j["amount"].num
        method = j["method"].string
        paidOn = j["paid_on"].date
        note = j["note"].string
    }
}

// MARK: - Orders

enum DriverStatus: String {
    case assigned, picked, delivered
    var label: String {
        switch self {
            case .assigned: "عند المندوب"
            case .picked: "في الطريق"
            case .delivered: "تم التسليم"
        }
    }
    var color: Color {
        switch self {
            case .assigned: GH.blue
            case .picked: GH.amber
            case .delivered: GH.green
        }
    }
}

struct OrderEvent: Hashable {
    var type: String
    var note: String?
    var at: Date?

    init(_ j: J) {
        type = j["type"].str
        note = j["note"].string
        at = j["at"].date
    }

    var label: String {
        switch type {
        case "created": "تم إنشاء الطلب"
        case "purchased": "تم الشراء"
        case "shipped": "في الطريق لعُمان"
        case "arrived": "وصل مسقط"
        case "out_for_delivery": "خرج للتوصيل"
        case "label": "طُبعت البوليصة"
        case "assigned": "سُلّم للمندوب"
        case "unassigned": "سُحب من المندوب"
        case "picked": "المندوب استلم الطلب"
        case "delivered": "تم التسليم"
        case "cancelled": "إلغاء"
        case "requested": "رجع لانتظار الشراء"
        case "paid": "دفع أونلاين"
        case "returned": "مرتجع"
        default: type
        }
    }
    var icon: String {
        switch type {
        case "created": "doc.text.fill"
        case "purchased": "bag.fill"
        case "arrived": "airplane"
        case "shipped": "paperplane.fill"
        case "label": "barcode"
        case "assigned", "unassigned": "person.fill"
        case "picked", "out_for_delivery": "car.fill"
        case "delivered": "checkmark.seal.fill"
        case "cancelled": "xmark.circle.fill"
        case "paid": "creditcard.fill"
        case "returned": "arrow.uturn.left.circle.fill"
        default: "circle.fill"
        }
    }
    var color: Color {
        switch type {
        case "purchased": GH.statusPurchased
        case "arrived": GH.statusArrived
        case "shipped", "out_for_delivery": GH.teal
        case "assigned", "picked": GH.blue
        case "delivered": GH.statusDelivered
        case "cancelled": GH.red
        case "paid": GH.green
        case "returned": GH.amber
        default: GH.secondary
        }
    }
}

struct Order: Identifiable, Hashable {
    let id: String
    var orderNo: Int
    var refNo: String?
    var customerId: String
    var tripId: String?
    var trackingToken: String?
    var trip: String?
    var deliveryFee: Double
    var notes: String?
    var createdAt: Date?
    var items: [OrderItem]
    var payments: [Payment]
    var driverId: String?
    var deliveryAddress: String?
    var deliveryCollect = false
    var driverStatus: DriverStatus?
    var driverNote: String?
    var deliveryPhotoPath: String?
    var driverDeliveredAt: Date?
    var labelPrintedAt: Date?
    var events: [OrderEvent] = []
    var deliveryMethod: DeliveryMethod?
    var carrierTracking: String?
    var storeOrderNumber: String?
    var codAmount: Double?
    var discount: Double = 0
    var discountLabel: String?
    var tax: Double = 0
    var storeSource: String?
    var paidOnline = false

    var fromStore: Bool { storeOrderNumber != nil }
    var sourceLabel: String { storeSource == "app" ? "من التطبيق" : "من الموقع" }
    var toCollect: Double { codAmount ?? ((deliveryCollect && deliveryFee > 0) ? deliveryFee : 0) }
    var carrierIsLink: Bool { carrierTracking.map { $0.hasPrefix("http://") || $0.hasPrefix("https://") } ?? false }
    var waybillNo: String { "GH-" + String(format: "%06d", orderNo) }
    var invoiceNo: String { (refNo?.isEmpty == false) ? refNo! : invoiceNumber(orderNo, createdAt) }
    var activeItems: [OrderItem] { items.filter { $0.status != .cancelled } }
    var itemsTotal: Double { activeItems.reduce(0) { $0 + $1.price } }
    var total: Double { itemsTotal + deliveryFee + tax - discount }
    var netSales: Double { itemsTotal - discount }
    var costOmr: Double { activeItems.reduce(0) { $0 + ($1.costOmr ?? 0) } }
    var itemProfit: Double { netSales - costOmr }
    var paid: Double { payments.reduce(0) { $0 + $1.amount } }
    var remaining: Double { total - paid }
    var hasBalance: Bool { remaining > 0.0005 }
    var customerBalance: Double { paid - costOmr }
    var trackingUrl: String? { trackingToken.map { AppConfig.trackingBaseUrl + $0 } }

    var taxFreePending: [String: Double] {
        var m: [String: Double] = [:]
        for i in activeItems where i.hasTaxFree && !i.taxFreeReceived {
            m[i.costCurrency ?? "EUR", default: 0] += i.taxFreeAmount
        }
        return m
    }

    /// The least-advanced status among active items.
    var overallStatus: ItemStatus {
        let a = activeItems
        if a.isEmpty { return .cancelled }
        return a.map(\.status).min() ?? .delivered
    }

    init(_ j: J) {
        id = j["id"].str
        orderNo = j["order_no"].int ?? 0
        refNo = j["ref_no"].string
        customerId = j["customer_id"].str
        tripId = j["trip_id"].string
        trackingToken = j["tracking_token"].string
        trip = j["trip"].string
        deliveryFee = j["delivery_fee"].num
        notes = j["notes"].string
        createdAt = j["created_at"].date
        let itemsRaw = j["items"].isNull ? j["gh_order_items"] : j["items"]
        let paysRaw = j["payments"].isNull ? j["gh_payments"] : j["payments"]
        let old = Date(timeIntervalSince1970: 0)
        items = itemsRaw.array.map(OrderItem.init).sorted { ($0.createdAt ?? old) < ($1.createdAt ?? old) }
        payments = paysRaw.array.map(Payment.init).sorted { ($0.paidOn ?? old) < ($1.paidOn ?? old) }
        driverId = j["driver_id"].string
        deliveryAddress = j["delivery_address"].string
        deliveryCollect = j["delivery_collect"].bool
        driverStatus = DriverStatus(rawValue: j["driver_status"].str)
        driverNote = j["driver_note"].string
        deliveryPhotoPath = j["delivery_photo_path"].string
        driverDeliveredAt = j["driver_delivered_at"].date
        labelPrintedAt = j["label_printed_at"].date
        deliveryMethod = DeliveryMethod(rawValue: j["delivery_method"].str)
        carrierTracking = j["carrier_tracking"].string
        storeOrderNumber = j["store_order_number"].string
        codAmount = j["cod_amount"].double
        discount = j["discount"].num
        discountLabel = j["discount_label"].string
        tax = j["tax"].num
        storeSource = j["store_source"].string
        paidOnline = j["store_paid_online"].bool
        events = j["events"].array.map(OrderEvent.init)
    }

    static func == (a: Order, b: Order) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - Drivers

struct Driver: Identifiable, Hashable {
    let id: String
    var name: String
    var phone: String?
    var userId: String?
    var active = true

    init(_ j: J) {
        id = j["id"].str
        name = j["name"].str
        phone = j["phone"].string
        userId = j["user_id"].string
        active = j["active"].raw as? Bool ?? true
    }
}

/// An order as a driver sees it: no prices.
struct DriverOrder: Identifiable, Hashable {
    struct Line: Hashable { var brand: String?; var name: String; var details: String? }
    let id: String
    var invoiceNo: String
    var customerName: String
    var customerPhone, customerCity, address: String?
    var deliveryFee: Double
    var collect: Bool
    var status: DriverStatus?
    var note, photoPath, photoUrl, waybillNo: String?
    var deliveredAt: Date?
    var customerIsMale = false
    var codAmount: Double?
    var items: [Line]

    var toCollect: Double { codAmount ?? ((collect && deliveryFee > 0) ? deliveryFee : 0) }
    var isCod: Bool { codAmount != nil }
    var isDone: Bool { status == .delivered }

    init(_ j: J) {
        id = j["id"].str
        invoiceNo = j["ref_no"].string ?? invoiceNumber(j["order_no"].int ?? 0, j["created_at"].date)
        customerName = j["customer_name"].str
        customerPhone = j["customer_phone"].string
        customerCity = j["customer_city"].string
        address = j["address"].string
        deliveryFee = j["delivery_fee"].num
        collect = j["delivery_collect"].bool
        status = DriverStatus(rawValue: j["driver_status"].str)
        note = j["driver_note"].string
        photoPath = j["delivery_photo_path"].string
        photoUrl = j["delivery_photo_url"].string
        waybillNo = j["waybill_no"].string
        customerIsMale = j["customer_gender"].string == "m"
        codAmount = j["cod_amount"].double
        deliveredAt = j["driver_delivered_at"].date
        items = j["items"].array.map { Line(brand: $0["brand"].string, name: $0["name"].str, details: $0["details"].string) }
    }
}

// MARK: - Purchase invoices

struct PurchaseInvoice: Identifiable, Hashable {
    let id: String
    var store: String
    var invoiceNo: String?
    var purchasedOn: Date?
    var country: String?
    var currency: String
    var rate: Double
    var totalAmount: Double
    var notes: String?
    var totalOmr: Double { totalAmount * rate }

    init(_ j: J) {
        id = j["id"].str
        store = j["store"].str
        invoiceNo = j["invoice_no"].string
        purchasedOn = j["purchased_on"].date
        country = j["country"].string
        currency = j["currency"].string ?? "EUR"
        rate = j["exchange_rate"].num
        totalAmount = j["total_amount"].num
        notes = j["notes"].string
    }
}

/// Fallback exchange rates (OMR per one unit).
let defaultRates: [String: Double] = ["EUR": 0.42, "AED": 0.105, "GBP": 0.49, "USD": 0.385, "CHF": 0.44, "SAR": 0.1026, "OMR": 1.0]

// MARK: - Piece requests

struct PieceRequest: Identifiable, Hashable {
    let id: String
    var customerName: String
    var customerPhone: String?
    var name: String
    var brand, category, description, url, imageUrl: String?
    var status: String
    var orderId: String?
    var createdAt: Date?

    var isOpen: Bool { ["pending", "reviewing", "found"].contains(status) }
    var statusLabel: String {
        switch status {
        case "pending": "جديد"
        case "reviewing": "قيد البحث"
        case "found": "لقيناها"
        case "not_found": "غير متوفرة"
        case "ordered": "تحوّل لطلب"
        case "cancelled": "ملغي"
        default: status
        }
    }
    var statusColor: Color {
        switch status {
        case "pending": GH.blue
        case "reviewing": GH.amber
        case "found": GH.green
        case "ordered": GH.burgundy
        default: GH.secondary
        }
    }

    init(_ j: J) {
        id = j["id"].str
        customerName = j["customer_name"].str
        customerPhone = j["customer_phone"].string
        name = j["name"].str
        brand = j["brand"].string
        category = j["category"].string
        description = j["description"].string
        url = j["url"].string
        imageUrl = j["image_url"].string
        status = j["status"].string ?? "pending"
        orderId = j["order_id"].string
        createdAt = j["created_at"].date
    }
}
