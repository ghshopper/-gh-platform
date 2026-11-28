import SwiftUI

/// A store product as the admin app shows and edits it.
struct AdminProduct: Identifiable, Hashable {
    var raw: [String: Any]
    init(_ raw: [String: Any]) { self.raw = raw }

    private var j: J { J(raw) }
    var id: Int { j["id"].int ?? 0 }
    var nameAr: String { j["name_ar"].str }
    var nameEn: String { j["name_en"].str }
    var name: String { nameAr.trimmingCharacters(in: .whitespaces).isEmpty ? nameEn : nameAr }
    var brand: String { j["brand_name_en"].string ?? j["brand_name_ar"].str }
    var price: Double { j["price"].num }
    var comparePrice: Double? { j["compare_price"].num > 0 ? j["compare_price"].num : nil }
    var stock: Int { j["stock_quantity"].int ?? 0 }
    var onOrder: Bool { j["availability"].string == "on_order" }
    var active: Bool { j["status"].string == "active" }
    var gender: String? { j["gender"].string }
    var origin: String? { j["origin"].string }
    var featured: Bool { j["is_featured"].bool }
    var categoryId: Int? { j["category_id"].int }
    var categoryName: String? { j["category_name"].string }
    var image: URL? { j["primary_image"].string.flatMap { URL(string: siteURL($0)) } }
    var onSale: Bool { comparePrice != nil && comparePrice! < price }
    var sellPrice: Double { onSale ? comparePrice! : price }

    func merged(_ changes: [String: Any]) -> AdminProduct { AdminProduct(raw.merging(changes) { _, b in b }) }

    static func == (a: AdminProduct, b: AdminProduct) -> Bool { a.id == b.id && a.price == b.price && a.comparePrice == b.comparePrice && a.active == b.active && a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Absolute URL for a path on ghshopper.com.
func siteURL(_ path: String) -> String {
    if path.hasPrefix("http") { return path }
    let site = AppConfig.apiBaseUrl.replacingOccurrences(of: "/api", with: "")
    return site + (path.hasPrefix("/") ? "" : "/") + path
}

/// Loads store products 60 at a time, with search.
@MainActor
final class ProductLoader: ObservableObject {
    @Published var items: [AdminProduct] = []
    @Published var loading = false
    @Published var more = false
    @Published var total = 0
    @Published var error: String?
    private var page = 1
    private var task: Task<Void, Never>?

    func search(_ q: String) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            if !Task.isCancelled { await load(q) }
        }
    }

    func load(_ q: String, next: Bool = false) async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let p = next ? page + 1 : 1
            let enc = q.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let res = J(try await Api.shared.get("/admin/products?per_page=60&page=\(p)\(enc.isEmpty ? "" : "&search=\(enc)")"))
            let rows = res.dict != nil ? res["data"] : res
            let list = rows.array.compactMap { $0.dict }.map(AdminProduct.init)
            items = next ? items + list : list
            page = p
            total = res["total"].int ?? items.count
            more = (res["last_page"].int ?? 1) > p
        } catch { self.error = error.localizedDescription }
    }

    func replace(_ p: AdminProduct) {
        if let i = items.firstIndex(where: { $0.id == p.id }) { items[i] = p }
    }
}

/// Search + grid of every store product. Used by the products page and the story picker.
struct ProductBrowser: View {
    @ObservedObject var loader: ProductLoader
    var isSelected: ((AdminProduct) -> Bool)? = nil
    var onPrice: ((AdminProduct) -> Void)? = nil
    let onTap: (AdminProduct) -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(GH.secondary)
                TextField("ابحث باسم المنتج أو البراند", text: $query)
                    .onChange(of: query) { _, q in loader.search(q) }
            }
            .padding(10)
            .background(GH.card, in: RoundedRectangle(cornerRadius: 12))
            if loader.loading && loader.items.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if let e = loader.error, loader.items.isEmpty {
                VStack {
                    EmptyState(icon: "wifi.exclamationmark", title: "ما قدرنا نجيب المنتجات", message: e)
                    Button("حاول مرة ثانية") { Task { await loader.load(query) } }
                }
            } else if loader.items.isEmpty {
                EmptyState(icon: "magnifyingglass", title: "ما في منتجات بهذا الاسم")
            } else {
                Text("\(loader.total) منتج").font(.ghSmall).foregroundStyle(GH.secondary).padding(.horizontal, 6)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 12)], spacing: 12) {
                    ForEach(loader.items) { p in
                        ProductCard(product: p, selected: isSelected?(p), onPrice: onPrice.map { f in { f(p) } })
                            .onTapGesture { onTap(p) }
                            .onLongPressGesture { onPrice?(p) }
                    }
                }
                if loader.more {
                    Button(loader.loading ? "يحمّل…" : "عرض المزيد") { Task { await loader.load(query, next: true) } }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(GH.card, in: RoundedRectangle(cornerRadius: 14))
                        .disabled(loader.loading)
                }
            }
        }
        .task { if loader.items.isEmpty { await loader.load(query) } }
    }
}

struct ProductCard: View {
    let product: AdminProduct
    var selected: Bool? = nil
    var onPrice: (() -> Void)? = nil

    var body: some View {
        let p = product
        let on = selected == true
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                GH.imageBg
                AsyncImage(url: p.image) { $0.resizable().scaledToFit() } placeholder: {
                    Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(GH.tertiary)
                }
                .padding(12)
                HStack(spacing: 4) {
                    if !p.active { pill("مخفي", GH.secondary) }
                    if p.onSale { pill("خصم", GH.burgundy) }
                }
                .padding(8)
                if let selected {
                    Circle().fill(selected ? GH.burgundy : Color.white.opacity(0.9))
                        .overlay(Circle().stroke(selected ? GH.burgundy : GH.tertiary, lineWidth: 1.5))
                        .overlay(Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).opacity(selected ? 1 : 0))
                        .frame(width: 26, height: 26)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(8)
                }
                if let onPrice {
                    Button(action: onPrice) {
                        Image(systemName: "tag.fill").font(.system(size: 14)).foregroundStyle(GH.burgundy)
                            .frame(width: 32, height: 32).background(GH.card, in: Circle()).shadow(color: .black.opacity(0.1), radius: 4)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(6)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 3) {
                if !p.brand.isEmpty {
                    Text(p.brand.uppercased()).font(Font_.plex(10.5, .semibold)).tracking(1.2).foregroundStyle(GH.gold).lineLimit(1)
                }
                Text(p.name).font(Font_.plex(13)).foregroundStyle(GH.label).lineLimit(2, reservesSpace: true)
                HStack(spacing: 6) {
                    Text(Fmt.omr(p.sellPrice)).font(Font_.plex(14, .bold)).foregroundStyle(GH.burgundy).lineLimit(1)
                    if p.onSale { Text(Fmt.plainOmr(p.price)).font(Font_.plex(11.5)).strikethrough().foregroundStyle(GH.tertiary).lineLimit(1) }
                }
            }
            .padding(12)
        }
        .background(GH.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? GH.burgundy : .clear, lineWidth: 2))
        .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
        .contentShape(Rectangle())
    }

    private func pill(_ t: String, _ c: Color) -> some View {
        Text(t).font(Font_.plex(11, .semibold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3).background(c, in: Capsule())
    }
}

// MARK: - Products page

struct ProductsView: View {
    @StateObject private var loader = ProductLoader()
    @State private var editing: AdminProduct?
    @State private var pricing: AdminProduct?
    @State private var story = false

    var body: some View {
        ScrollView {
            ProductBrowser(loader: loader, onPrice: { pricing = $0 }) { editing = $0 }
                .padding(16)
        }
        .refreshable { await loader.load("") }
        .ghPage()
        .navigationTitle("المنتجات")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { story = true } label: { Image(systemName: "camera.on.rectangle") } } }
        .sheet(item: $editing) { p in ProductEditView(product: p) { loader.replace($0) } }
        .sheet(item: $pricing) { p in QuickPriceView(product: p) { loader.replace($0) } }
        .sheet(isPresented: $story) { StoryPickView() }
    }
}

// MARK: - Edit one product

struct ProductEditView: View {
    let product: AdminProduct
    var onSaved: (AdminProduct) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var nameAr: String
    @State private var nameEn: String
    @State private var price: String
    @State private var sale: String
    @State private var stock: String
    @State private var onOrder: Bool
    @State private var active: Bool
    @State private var featured: Bool
    @State private var gender: String
    @State private var origin: String
    @State private var categoryId: Int?
    @State private var categoryPath: String?
    @State private var saving = false
    @State private var error: String?
    @State private var pickCategory = false
    @State private var story = false

    init(product p: AdminProduct, onSaved: @escaping (AdminProduct) -> Void) {
        product = p
        self.onSaved = onSaved
        _nameAr = State(initialValue: p.nameAr)
        _nameEn = State(initialValue: p.nameEn)
        _price = State(initialValue: String(format: "%.3f", p.price))
        _sale = State(initialValue: p.onSale ? String(format: "%.3f", p.comparePrice!) : "")
        _stock = State(initialValue: "\(p.stock)")
        _onOrder = State(initialValue: p.onOrder)
        _active = State(initialValue: p.active)
        _featured = State(initialValue: p.featured)
        _gender = State(initialValue: p.gender ?? "")
        _origin = State(initialValue: p.origin ?? "")
        _categoryId = State(initialValue: p.categoryId)
        _categoryPath = State(initialValue: p.categoryName)
    }

    var body: some View {
        let p = product
        FormSheet(title: "تعديل المنتج", saving: saving, onSave: save) {
            Section {
                AsyncImage(url: p.image) { $0.resizable().scaledToFit() } placeholder: { Image(systemName: "photo").font(.largeTitle).foregroundStyle(GH.tertiary) }
                    .frame(height: 200).frame(maxWidth: .infinity)
                if !p.brand.isEmpty { Text(p.brand.uppercased()).font(Font_.plex(12, .semibold)).tracking(1.6).foregroundStyle(GH.gold) }
            }
            Section("الاسم") {
                FieldRow(label: "عربي", text: $nameAr)
                FieldRow(label: "إنجليزي", text: $nameEn)
            }
            Section {
                AmountRow(label: "السعر", text: $price)
                AmountRow(label: "بعد الخصم", text: $sale)
            } header: { Text("السعر") } footer: { Text("اترك سعر الخصم فاضي إذا ما عليه خصم.") }
            Section("التوفر") {
                Picker("", selection: $onOrder) { Text("تسليم فوري").tag(false); Text("بالطلب").tag(true) }.pickerStyle(.segmented)
                FieldRow(label: "الكمية", text: $stock, keyboard: .numberPad)
                Toggle(isOn: $active) { VStack(alignment: .leading) { Text("ظاهر في المتجر"); Text(active ? "العملاء يشوفونه" : "مخفي عن العملاء").font(.ghSmall).foregroundStyle(GH.secondary) } }
                Toggle(isOn: $featured) { VStack(alignment: .leading) { Text("منتج مميز"); Text("يطلع في «منتجات مميزة»").font(.ghSmall).foregroundStyle(GH.secondary) } }
            }
            Section("التصنيف") {
                Button { pickCategory = true } label: {
                    Tile(categoryPath ?? "بدون تصنيف", subtitle: "القسم › الفئة › الفرعية") { IconBox(icon: "square.stack.3d.up.fill", color: GH.gold) }
                }.buttonStyle(.plain)
            }
            Section("لمن") {
                Picker("", selection: $gender) { Text("نسائي").tag("women"); Text("رجالي").tag("men"); Text("للجنسين").tag("unisex"); Text("بدون").tag("") }.pickerStyle(.segmented)
            }
            Section("يُشحن من") {
                Picker("", selection: $origin) { Text("عُمان").tag("oman"); Text("دبي").tag("dubai"); Text("أوروبا").tag("europe"); Text("تلقائي").tag("") }.pickerStyle(.segmented)
            }
            Section {
                Button { story = true } label: { Tile("اعمل له ستوري") { IconBox(icon: "camera.on.rectangle.fill", color: GH.pink) } }.buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $pickCategory) { CategoryPicker(selected: categoryId) { categoryId = $0.0; categoryPath = $0.1 } }
        .sheet(isPresented: $story) { StoryComposeView(products: [StoryProduct(p)]) }
        .errorAlert($error)
    }

    private func save() async {
        let p = product
        guard let pr = Fmt.parseAmount(price), pr > 0 else { error = "اكتب السعر"; return }
        let s = sale.nilIfEmpty == nil ? 0 : Fmt.parseAmount(sale)
        guard let s, !(s > 0 && s >= pr) else { error = "سعر الخصم لازم يكون أقل من السعر"; return }
        saving = true
        do {
            let res = J(try await Api.shared.post("/admin/products/\(p.id)/quick", [
                "name_ar": nameAr.nilIfEmpty ?? p.name, "name_en": nameEn.trimmingCharacters(in: .whitespaces), "price": pr, "compare_price": s,
                "stock_quantity": Int(Fmt.normalizeDigits(stock)) ?? p.stock, "availability": onOrder ? "on_order" : "instant",
                "status": active ? "active" : "draft", "gender": gender.isEmpty ? nil : gender, "origin": origin.isEmpty ? nil : origin, "is_featured": featured,
            ]))
            var data = res["data"].dict ?? p.raw
            if categoryId != p.categoryId, let cid = categoryId {
                let r = J(try await Api.shared.patch("/admin/products/\(p.id)/quick", ["category_id": cid]))
                data.merge(r["product"].dict ?? [:]) { _, b in b }
                data["category_id"] = cid
                data["category_name"] = categoryPath?.components(separatedBy: " › ").last
            }
            onSaved(AdminProduct(data))
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Quick price

struct QuickPriceView: View {
    let product: AdminProduct
    var onSaved: (AdminProduct) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var price = ""
    @State private var sale = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        let p = product
        FormSheet(title: "تغيير السعر", saving: saving, onSave: save) {
            Section {
                Tile(p.name, subtitle: p.brand, showChevron: false) {
                    AsyncImage(url: p.image) { $0.resizable().scaledToFit() } placeholder: { GH.imageBg }
                        .frame(width: 44, height: 44).background(GH.imageBg).clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            Section {
                AmountRow(label: "السعر", text: $price)
                AmountRow(label: "بعد الخصم", text: $sale)
            } header: { Text("السعر") } footer: { Text("اترك سعر الخصم فاضي إذا ما عليه خصم.") }
        }
        .onAppear {
            if price.isEmpty {
                price = String(format: "%.3f", p.price)
                sale = p.onSale ? String(format: "%.3f", p.comparePrice!) : ""
            }
        }
        .errorAlert($error)
    }

    private func save() async {
        guard let pr = Fmt.parseAmount(price), pr > 0 else { error = "اكتب السعر"; return }
        let s = sale.nilIfEmpty == nil ? 0 : Fmt.parseAmount(sale)
        guard let s, !(s > 0 && s >= pr) else { error = "سعر الخصم لازم يكون أقل من السعر"; return }
        saving = true
        do {
            let r = J(try await Api.shared.patch("/admin/products/\(product.id)/quick", ["price": pr, "compare_price": s]))
            var changes: [String: Any] = ["price": pr, "compare_price": s]
            changes.merge(r["product"].dict ?? [:]) { _, b in b }
            onSaved(product.merged(changes))
            dismiss()
        } catch { saving = false; self.error = error.localizedDescription }
    }
}

// MARK: - Category picker

struct CategoryPicker: View {
    var selected: Int?
    let onPick: ((Int, String)) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [(id: Int, parent: Int?, name: String, count: Int)] = []
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    private static var cache: [[String: Any]]?

    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView() }
                else if let e = error { Text(e).foregroundStyle(GH.red) }
                else if !query.isEmpty {
                    let q = Fmt.normalizeDigits(query).lowercased()
                    ForEach(rows.filter { path($0.id).lowercased().contains(q) }, id: \.id) { c in
                        Button { pick(c.id) } label: {
                            VStack(alignment: .leading) { Text(c.name).foregroundStyle(GH.label); Text(path(c.id)).font(.ghSmall).foregroundStyle(GH.secondary) }
                        }
                    }
                } else {
                    ForEach(rows.filter { r in r.parent == nil || !rows.contains { $0.id == r.parent } }, id: \.id) { root in
                        Section {
                            row(root, depth: 0)
                            ForEach(children(root.id), id: \.id) { c in
                                row(c, depth: 1)
                                ForEach(children(c.id), id: \.id) { row($0, depth: 2) }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "ابحث عن تصنيف")
            .navigationTitle("التصنيف")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } } }
            .task { await load() }
        }
    }

    private func children(_ id: Int) -> [(id: Int, parent: Int?, name: String, count: Int)] { rows.filter { $0.parent == id } }

    private func row(_ c: (id: Int, parent: Int?, name: String, count: Int), depth: Int) -> some View {
        Button { pick(c.id) } label: {
            HStack {
                Image(systemName: c.id == selected ? "checkmark.circle.fill" : (depth == 0 ? "folder.fill" : "circle"))
                    .foregroundStyle(c.id == selected ? GH.burgundy : (depth == 0 ? GH.gold : GH.tertiary))
                Text(c.name).font(depth == 0 ? .ghHeadline : .ghBody).foregroundStyle(GH.label)
                Spacer()
                if c.count > 0 { Text("\(c.count)").font(.ghSmall).foregroundStyle(GH.secondary) }
            }
            .padding(.leading, CGFloat(depth) * 18)
        }
    }

    private func path(_ id: Int) -> String {
        var parts: [String] = []
        var cur = rows.first { $0.id == id }
        var guardN = 0
        while let c = cur, guardN < 7 {
            parts.insert(c.name, at: 0)
            cur = c.parent.flatMap { p in rows.first { $0.id == p } }
            guardN += 1
        }
        return parts.joined(separator: " › ")
    }

    private func pick(_ id: Int) { onPick((id, path(id))); dismiss() }

    private func build(_ raw: [[String: Any]]) {
        rows = raw.compactMap { r in
            let j = J(r)
            guard let id = j["id"].int else { return nil }
            let name = j["name_ar"].string?.nilIfEmpty ?? j["name_en"].str
            return (id, j["parent_id"].int, name, j["products_count"].int ?? 0)
        }
    }

    private func load() async {
        if let c = Self.cache { build(c); loading = false }
        do {
            let res = J(try await Api.shared.get("/admin/categories"))
            let list = (res.dict != nil ? res["data"] : res).array.compactMap(\.dict)
            Self.cache = list
            build(list)
        } catch { if rows.isEmpty { self.error = error.localizedDescription } }
        loading = false
    }
}
