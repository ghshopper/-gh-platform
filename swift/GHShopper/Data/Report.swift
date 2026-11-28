import SwiftUI

/// Monthly Excel-compatible report (CSV with a UTF-8 BOM so Arabic opens
/// correctly in Excel and Numbers).
@MainActor
enum Report {
    private static func cell(_ v: Any?) -> String { "\"\(String(describing: v ?? "").replacingOccurrences(of: "\"", with: "\"\""))\"" }
    private static func n(_ v: Double) -> String { String(format: "%.3f", v) }

    static func month(year: Int, month: Int, store: Store) throws -> URL {
        let cal = Calendar.current
        func inMonth(_ d: Date?) -> Bool {
            guard let d else { return false }
            let c = cal.dateComponents([.year, .month], from: d)
            return c.year == year && c.month == month
        }
        let orders = store.orders.filter { inMonth($0.createdAt) }.sorted { $0.orderNo < $1.orderNo }
        var rows: [[Any?]] = [["رقم الفاتورة", "التاريخ", "العميل", "الرحلة", "عدد القطع", "مبيعات القطع", "الخصم", "الضريبة", "التوصيل",
                               "الإجمالي", "المدفوع", "المتبقي", "تكلفة الشراء (ر.ع)", "الربح التقديري"]]
        var sales = 0.0, delivery = 0.0, paid = 0.0, cost = 0.0, discount = 0.0, tax = 0.0, total = 0.0
        for o in orders {
            rows.append([o.invoiceNo, Fmt.date(o.createdAt), store.customerName(o), store.trip(o.tripId)?.name ?? o.trip ?? "", o.activeItems.count,
                         n(o.itemsTotal), n(o.discount), n(o.tax), n(o.deliveryFee), n(o.total), n(o.paid), n(o.remaining), n(o.costOmr), n(o.itemProfit)])
            sales += o.itemsTotal; discount += o.discount; tax += o.tax; total += o.total
            delivery += o.deliveryFee; paid += o.paid; cost += o.costOmr
        }
        rows.append([])
        rows.append(["المجموع", "", "", "", "", n(sales), n(discount), n(tax), n(delivery), n(total), n(paid), n(total - paid), n(cost), n(sales - discount - cost)])
        rows.append([])
        rows.append(["القطع"])
        rows.append(["رقم الفاتورة", "العميل", "البراند", "القطعة", "الحالة", "سعر البيع", "مكان الشراء", "سعر الشراء", "العملة", "بالريال", "تاكس فري", "استُلم"])
        for o in orders {
            for i in o.activeItems {
                rows.append([o.invoiceNo, store.customerName(o), i.brand ?? "", i.name, i.status.label, n(i.price), i.purchasePlace?.label ?? "",
                             i.costAmount.map { String(format: "%.2f", $0) } ?? "", i.costCurrency ?? "", i.costOmr.map(n) ?? "",
                             i.hasTaxFree ? String(format: "%.2f", i.taxFreeAmount) : "", i.hasTaxFree ? (i.taxFreeReceived ? "نعم" : "لا") : ""])
            }
        }
        let csv = rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n")
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(csv.data(using: .utf8)!)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GH-Shopper-\(year)-\(Fmt.two(month)).csv")
        try data.write(to: url)
        return url
    }
}

struct ReportMonthPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var error: String?
    private let names = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]

    var body: some View {
        NavigationStack {
            List(0..<6, id: \.self) { k in
                let d = Calendar.current.date(byAdding: .month, value: -k, to: Date())!
                let c = Calendar.current.dateComponents([.year, .month], from: d)
                Button("\(names[(c.month ?? 1) - 1]) \(c.year ?? 0)") {
                    do { file = try Report.month(year: c.year ?? 0, month: c.month ?? 1, store: store) } catch { self.error = error.localizedDescription }
                }
            }
            .navigationTitle("تقرير Excel · اختر الشهر")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
            .sheet(item: Binding(get: { file.map { IdURL(url: $0) } }, set: { file = $0?.url })) { ShareSheet(items: [$0.url]) }
            .errorAlert($error)
        }
    }
}
