import SwiftUI
import VisionKit

// MARK: - Scanner

/// Finds the order a scanned (or typed) code points to: the waybill QR
/// (…/track/?t=<token>), the bare token, the invoice ref or the order number.
@MainActor
func orderFromCode(_ code: String, store: Store) -> Order? {
    let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !c.isEmpty else { return nil }
    var t = URLComponents(string: c)?.queryItems?.first { $0.name == "t" }?.value
    if t == nil, let r = c.range(of: "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", options: .regularExpression) {
        t = String(c[r])
    }
    if let t, let o = store.orderBy(token: t.lowercased()) ?? store.orderBy(token: t) { return o }
    let upper = c.uppercased()
    if let o = store.orders.first(where: { ($0.refNo ?? "").uppercased() == upper || $0.invoiceNo.uppercased() == upper || $0.waybillNo == upper || $0.storeOrderNumber?.uppercased() == upper }) {
        return o
    }
    let digits = c.matches(of: #/\d{3,}/#).map { String($0.output) }
    for d in digits.reversed() {
        if let o = store.orders.first(where: { $0.orderNo == Int(d) || ($0.refNo ?? "").filter(\.isNumber) == d }) { return o }
    }
    return nil
}

struct ScannerView: View {
    let onFound: (Order) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var manual = ""
    @State private var error: String?
    @State private var done = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    CodeScanner { handle($0) }
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(GH.goldLight, lineWidth: 2))
                } else {
                    EmptyState(icon: "camera", title: "الكاميرا مب متاحة", message: "اكتب رقم الطلب أو الفاتورة تحت.")
                        .frame(maxHeight: .infinity)
                }
                HStack {
                    TextField("أو اكتب رقم الطلب / الفاتورة", text: $manual).textFieldStyle(.roundedBorder).onSubmit { handle(manual) }
                    Button("فتح") { handle(manual) }.buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .background(GH.bg)
            .navigationTitle("امسح كود الطلب")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
            .errorAlert($error)
        }
    }

    private func handle(_ code: String) {
        guard !done else { return }
        if let o = orderFromCode(code, store: store) {
            done = true
            dismiss()
            onFound(o)
        } else if !code.isEmpty {
            error = "ما لقينا طلب لهذا الكود"
        }
    }
}

/// Live camera that reads QR codes and barcodes.
struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .balanced,
                                           recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let b) = item, let v = b.payloadStringValue {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onCode(v)
                    return
                }
            }
        }
    }
}

// MARK: - Global search

/// One search over orders, customers and store products.
struct SearchView: View {
    var todayOnly = false
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @State private var query = ""
    @State private var products: [AdminProduct] = []
    @State private var loading = false
    @State private var editing: AdminProduct?
    @State private var task: Task<Void, Never>?

    var body: some View {
        let q = Fmt.normalizeDigits(query).lowercased()
        let base = todayOnly ? store.orders.filter { $0.createdAt.map(Calendar.current.isDateInToday) ?? false } : store.orders
        let orders = q.isEmpty ? (todayOnly ? base : []) : base.filter { o in
            ([store.customerName(o), store.customer(o.customerId)?.phone ?? "", o.invoiceNo, "\(o.orderNo)", o.storeOrderNumber ?? ""]
             + o.items.map { "\($0.brand ?? "") \($0.name)" }).joined(separator: " ").lowercased().contains(q)
        }
        let customers = q.isEmpty || todayOnly ? [] : store.customers.filter { ($0.name + " " + ($0.phone ?? "")).lowercased().contains(q) }
        ScrollView {
            VStack(spacing: 16) {
                if q.isEmpty && !todayOnly {
                    EmptyState(icon: "magnifyingglass", title: "ابحث في كل شي", message: "الطلبات، العملاء، والمنتجات.")
                }
                if !orders.isEmpty {
                    Section_(header: "الطلبات · \(orders.count)") {
                        ForEach(Array(orders.prefix(40).enumerated()), id: \.element.id) { i, o in
                            if i > 0 { RowDivider() }
                            Button { open(.order(o.id)) } label: { OrderRow(order: o) }.buttonStyle(.plain)
                        }
                    }
                }
                if !customers.isEmpty {
                    Section_(header: "العملاء · \(customers.count)") {
                        ForEach(Array(customers.prefix(20).enumerated()), id: \.element.id) { i, c in
                            if i > 0 { RowDivider(inset: 60) }
                            Button { open(.customer(c.id)) } label: { Tile(c.name, subtitle: c.phone) { Avatar(name: c.name) } }.buttonStyle(.plain)
                        }
                    }
                }
                if loading { ProgressView() }
                if !products.isEmpty && !todayOnly {
                    Section_(header: "المنتجات") {
                        ForEach(Array(products.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { RowDivider(inset: 70) }
                            Button { editing = p } label: {
                                Tile(p.name, subtitle: p.brand, value: Fmt.omr(p.sellPrice)) {
                                    AsyncImage(url: p.image) { $0.resizable().scaledToFit() } placeholder: { GH.imageBg }
                                        .frame(width: 44, height: 44).background(GH.imageBg).clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if !q.isEmpty && orders.isEmpty && customers.isEmpty && products.isEmpty && !loading {
                    EmptyState(icon: "magnifyingglass", title: "ما في نتائج")
                }
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "ابحث في الطلبات والعملاء والمنتجات")
        .onChange(of: query) { _, v in loadProducts(v) }
        .ghPage()
        .navigationTitle(todayOnly ? "طلبات اليوم" : "بحث")
        .sheet(item: $editing) { p in ProductEditView(product: p) { _ in } }
    }

    private func loadProducts(_ v: String) {
        task?.cancel()
        let q = Fmt.normalizeDigits(v).trimmingCharacters(in: .whitespaces)
        guard q.count >= 2, !todayOnly else { products = []; loading = false; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            loading = true
            defer { loading = false }
            let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let res = J(try? await Api.shared.get("/admin/products?per_page=12&page=1&search=\(enc)"))
            if Task.isCancelled { return }
            products = (res.dict != nil ? res["data"] : res).array.compactMap(\.dict).map(AdminProduct.init)
        }
    }
}
