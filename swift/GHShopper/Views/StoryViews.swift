import SwiftUI
import Vision
import CoreImage.CIFilterBuiltins

// MARK: - Data

/// A store product as the story needs it.
struct StoryProduct: Hashable {
    var id: Int
    var name: String
    var brand: String
    var price: Double
    var was: Double?
    var image: URL?

    init(_ p: AdminProduct) {
        let j = J(p.raw)
        let price = j["price"].num, compare = j["compare_price"].num
        let until = j["discount_expires_at"].date
        // same rule as the website: a discount counts while lower and not expired
        let onSale = compare > 0 && compare < price && (until == nil || until! > Date())
        id = p.id
        name = p.name
        brand = j["brand_name_en"].string ?? j["brand_name"].string ?? j["brand_name_ar"].str
        self.price = onSale ? compare : price
        was = onSale ? price : nil
        image = p.image
    }
}

/// One product on a story (editable).
struct StoryData: Identifiable {
    let id = UUID()
    var brand: String
    var name: String
    var price: Double
    var was: Double?
    var url: URL?
    var image: UIImage?
    var zoom: CGFloat = 1
    var shift: CGSize = .zero
    var showName = true

    var offPercent: Int? {
        guard let w = was, w > price, w > 0 else { return nil }
        return Int(((w - price) / w * 100).rounded())
    }
}

enum StoryTemplate: String, CaseIterable, Identifiable {
    case classic = "كلاسيك", arch = "القوس", tag = "بطاقة السعر", editorial = "مجلة", offer = "عرض / خصم", clean = "نظيف"
    var id: String { rawValue }
}

private enum SC {
    static let beige = Color(hex: 0xFFF3ECE1), beige2 = Color(hex: 0xFFE9DFCF), ink = Color(hex: 0xFF1F1915)
    static let sub = Color(hex: 0xFF6E6258), maroon = Color(hex: 0xFF5C0B16), gold = Color(hex: 0xFF967034)
    static let goldLight = Color(hex: 0xFFE2C88C)
}

private func latin(_ s: CGFloat, _ w: Font.Weight = .medium) -> Font { .custom("CormorantGaramond-Light", fixedSize: s).weight(w) }
private func ar(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { Font_.plex(s, w) }
func storyPrice(_ v: Double) -> String { String(format: "%.3f", v) }

// MARK: - Canvas (1080 × 1920)

struct StoryCanvas: View {
    let data: StoryData
    let template: StoryTemplate
    var cta = true
    static let size = CGSize(width: 1080, height: 1920)

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch template {
            case .classic: classic
            case .arch: arch
            case .tag: tag
            case .editorial: editorial
            case .offer: offer
            case .clean: clean
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .environment(\.layoutDirection, .rightToLeft)
    }

    // pieces

    @ViewBuilder private func photo(blend: Bool = true) -> some View {
        if let img = data.image {
            Image(uiImage: img).resizable().scaledToFit()
                .blendMode(blend ? .multiply : .normal)
                .scaleEffect(data.zoom)
                .offset(data.shift)
        }
    }
    private func box<V: View>(_ top: CGFloat, _ left: CGFloat, _ w: CGFloat, _ h: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().frame(width: w, height: h).offset(x: left, y: top)
    }
    private func centered<V: View>(_ top: CGFloat, @ViewBuilder _ v: () -> V) -> some View {
        v().frame(width: Self.size.width).offset(y: top)
    }
    private func brand(_ s: CGFloat, spacing: CGFloat = 0.2, color: Color = SC.ink, maxWidth: CGFloat = 900) -> some View {
        Text(data.brand.uppercased()).font(latin(s)).tracking(s * spacing).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.3).frame(maxWidth: maxWidth).environment(\.layoutDirection, .leftToRight)
    }
    @ViewBuilder private func name(_ s: CGFloat, color: Color = SC.sub, maxWidth: CGFloat = 900) -> some View {
        if data.showName && !data.name.trimmingCharacters(in: .whitespaces).isEmpty {
            Text(data.name).font(ar(s)).foregroundStyle(color).multilineTextAlignment(.center).lineLimit(2).frame(maxWidth: maxWidth)
        }
    }
    private func price(_ s: CGFloat, color: Color = SC.maroon, below: Bool = false) -> some View {
        let n = Text(storyPrice(data.price)).font(ar(s * 0.78, .semibold).monospacedDigit()).foregroundStyle(color)
        let c = Text("ر.ع").font(ar(s * 0.36, .medium)).foregroundStyle(color)
        return Group {
            if below { VStack(spacing: 6) { n; c } } else { HStack(spacing: s * 0.18) { n; c }.environment(\.layoutDirection, .leftToRight) }
        }
    }
    private func kicker(_ s: String, color: Color = SC.gold, size: CGFloat = 30) -> some View {
        Text(s).font(latin(size)).tracking(size * 0.42).foregroundStyle(color)
    }

    // 1 · Classic
    private var classic: some View {
        ZStack(alignment: .topLeading) {
            SC.beige
            centered(250) { Image("Logo").resizable().scaledToFit().frame(width: 170) }
            centered(470) { kicker("NEW IN") }
            box(530, 140, 800, 700) { photo() }
            centered(1250) {
                VStack(spacing: 8) {
                    brand(66)
                    name(38)
                    Rectangle().fill(SC.gold).frame(width: 70, height: 2).padding(.vertical, 22)
                    price(96)
                }
            }
            if cta { centered(1640) { Text("متوفر الحين في تطبيق GH Shopper").font(ar(32, .medium)).foregroundStyle(SC.sub) } }
        }
    }

    // 2 · Arch
    private var arch: some View {
        ZStack(alignment: .topLeading) {
            SC.beige2
            box(250, 130, 820, 1000) {
                ZStack(alignment: .topLeading) {
                    Color.white
                    UnevenRoundedRectangle(topLeadingRadius: 392, topTrailingRadius: 392).stroke(SC.goldLight, lineWidth: 2)
                        .frame(width: 784, height: 1100).offset(x: 18, y: 18)
                    box(170, 60, 700, 780) { photo() }
                }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 410, topTrailingRadius: 410))
            }
            VStack(spacing: 6) {
                brand(58, spacing: 0.22, maxWidth: 700)
                name(36, maxWidth: 700)
                HStack(spacing: 22) {
                    if cta { Text("اطلبه الحين").font(ar(28)).foregroundStyle(SC.goldLight) }
                    price(64, color: .white)
                }
                .padding(.horizontal, 44).padding(.vertical, 16)
                .background(SC.maroon, in: Capsule())
                .padding(.top, 28)
            }
            .padding(EdgeInsets(top: 56, leading: 60, bottom: 60, trailing: 60))
            .frame(width: 820).background(SC.beige)
            .offset(x: 130, y: 1250)
            centered(1648) { Image("StoryCheetah").resizable().scaledToFit().frame(width: 300) }
        }
    }

    // 3 · Price tag
    private var tag: some View {
        ZStack(alignment: .topLeading) {
            SC.beige
            centered(260) { VStack(spacing: 14) { brand(84); name(38) } }
            box(470, 90, 760, 980) { photo() }
            Path { p in
                p.move(to: CGPoint(x: 220 * 0.62, y: 160))
                p.addQuadCurve(to: CGPoint(x: 220 * 0.05, y: 0), control: CGPoint(x: 220 * 0.1, y: 16))
            }
            .stroke(SC.gold, lineWidth: 2.5).frame(width: 220, height: 160).offset(x: 690, y: 800)
            ZStack(alignment: .top) {
                TagShape().fill(SC.maroon)
                Circle().fill(SC.beige).frame(width: 30, height: 30).offset(y: 44)
                VStack(spacing: 0) {
                    kicker("PRICE", color: SC.goldLight, size: 24)
                    Rectangle().fill(SC.goldLight).frame(width: 50, height: 1).padding(.vertical, 14)
                    price(84, color: .white, below: true).minimumScaleFactor(0.5).frame(maxWidth: 260)
                    Rectangle().fill(SC.goldLight).frame(width: 50, height: 1).padding(.vertical, 14)
                    kicker("GH", color: SC.goldLight, size: 24)
                }
                .padding(.top, 110)
            }
            .frame(width: 300, height: 420)
            .rotationEffect(.degrees(8))
            .offset(x: 1080 - 70 - 300, y: 900)
            if cta {
                centered(1520) {
                    Text("اطلبه من التطبيق").font(ar(32, .medium)).foregroundStyle(SC.ink)
                        .padding(.horizontal, 48).padding(.vertical, 18).overlay(Rectangle().stroke(SC.ink, lineWidth: 1.5))
                }
            }
        }
    }

    // 4 · Editorial
    private var editorial: some View {
        let big = data.brand.uppercased()
        let parts = data.name.components(separatedBy: " · ")
        return ZStack(alignment: .topLeading) {
            SC.beige
            centered(250) {
                ZStack {
                    Text(big).font(latin(250)).foregroundStyle(SC.beige2)
                    Text(big).font(latin(250)).foregroundStyle(.clear).overlay(Text(big).font(latin(250)).foregroundStyle(SC.gold).opacity(0.55))
                }
                .lineLimit(1).minimumScaleFactor(0.2).frame(maxWidth: 980).environment(\.layoutDirection, .leftToRight)
            }
            box(360, 120, 840, 980) { photo() }
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("N° 01 — New in").font(latin(34)).foregroundStyle(SC.gold)
                    if data.showName && !data.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(parts.first ?? "").font(ar(42, .semibold)).foregroundStyle(SC.ink).lineLimit(2)
                        if parts.count > 1 { Text(parts.dropFirst().joined(separator: " · ")).font(ar(30)).foregroundStyle(SC.sub) }
                    } else {
                        Text(big).font(latin(44)).tracking(8).foregroundStyle(SC.ink)
                    }
                }
                Spacer()
                price(92, color: SC.ink)
            }
            .padding(.top, 34)
            .overlay(alignment: .top) { Rectangle().fill(SC.ink).frame(height: 1.5) }
            .frame(width: 900).offset(x: 90, y: 1350)
            HStack {
                Text("ghshopper.com").font(ar(30)).foregroundStyle(SC.sub)
                Spacer()
                Image("Logo").resizable().scaledToFit().frame(height: 60)
            }
            .frame(width: 900).offset(x: 90, y: 1560)
        }
    }

    // 5 · Offer
    private var offer: some View {
        let off = data.offPercent
        return ZStack(alignment: .topLeading) {
            SC.maroon
            box(250, 70, 940, 1380) { SC.beige }
            Text(off != nil ? "خصم \(off!)٪" : "عرض خاص").font(ar(44, .bold)).foregroundStyle(SC.maroon)
                .padding(EdgeInsets(top: 14, leading: 44, bottom: 14, trailing: 54))
                .background(RibbonShape().fill(SC.goldLight))
                .offset(x: 1080 - 360, y: 300)
            kicker("SPECIAL OFFER").offset(x: 130, y: 306)
            box(400, 170, 740, 760) { photo() }
            centered(1180) {
                VStack(spacing: 4) {
                    brand(56, maxWidth: 820)
                    name(34, maxWidth: 820)
                    HStack(spacing: 34) {
                        if let w = data.was, off != nil {
                            Text(storyPrice(w)).font(ar(46)).strikethrough(color: SC.sub).foregroundStyle(SC.sub)
                        }
                        price(100)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.top, 22)
                }
            }
            centered(1668) {
                VStack(spacing: 18) {
                    Image("StoryCheetahLight").resizable().scaledToFit().frame(width: 250)
                    Text(cta ? "العرض لفترة محدودة · في التطبيق" : "العرض لفترة محدودة").font(ar(30)).foregroundStyle(SC.goldLight)
                }
            }
        }
    }

    // 6 · Clean
    private var clean: some View {
        ZStack(alignment: .topLeading) {
            SC.beige
            centered(270) { Image("Logo").resizable().scaledToFit().frame(width: 120) }
            box(410, 110, 860, 850) { photo() }
            centered(1290) { VStack(spacing: 8) { brand(60, spacing: 0.24); name(36); price(84).padding(.top, 22) } }
            centered(1640) { Image("StoryCheetah").resizable().scaledToFit().frame(width: 170).opacity(0.8) }
        }
    }
}

private struct TagShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: 0))
            p.addLine(to: CGPoint(x: r.maxX, y: r.height * 0.16))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: 0, y: r.maxY))
            p.addLine(to: CGPoint(x: 0, y: r.height * 0.16))
            p.closeSubpath()
        }
    }
}

private struct RibbonShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: r.maxX, y: 0))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: 0, y: r.maxY))
            p.addLine(to: CGPoint(x: 22, y: r.midY))
            p.closeSubpath()
        }
    }
}

// MARK: - Background removal (Vision subject lift) and trim

enum Cutout {
    static func load(_ url: URL, removeBackground: Bool) async -> UIImage? {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("image/webp,image/png,image/jpeg,image/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: req), let img = UIImage(data: data) else { return nil }
        guard removeBackground else { return img }
        return await Task.detached(priority: .userInitiated) { lift(img) ?? img }.value
    }

    /// The piece without its background, trimmed to its edges.
    static func lift(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let req = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        guard (try? handler.perform([req])) != nil, let r = req.results?.first,
              let buf = try? r.generateMaskedImage(ofInstances: r.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let ci = CIImage(cvPixelBuffer: buf)
        guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
        return UIImage(cgImage: out)
    }
}

// MARK: - Pick products

struct StoryPickView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var loader = ProductLoader()
    @State private var chosen: [Int: StoryProduct] = [:]
    @State private var compose = false

    var body: some View {
        NavigationStack {
            ScrollView {
                ProductBrowser(loader: loader, isSelected: { chosen[$0.id] != nil }) { p in
                    if chosen[p.id] != nil { chosen[p.id] = nil } else { chosen[p.id] = StoryProduct(p) }
                }
                .padding(16)
            }
            .ghPage()
            .navigationTitle("ستوري المنتجات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: chosen.isEmpty ? "اختر منتج أو أكثر" : "التالي · \(chosen.count) \(chosen.count == 1 ? "منتج" : "منتجات")", icon: "sparkles") { compose = true }
                    .disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.6 : 1)
                    .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity).background(.bar)
            }
            .navigationDestination(isPresented: $compose) { StoryComposeView(products: Array(chosen.values), embedded: true) }
        }
    }
}

// MARK: - Design & share

struct StoryComposeView: View {
    let products: [StoryProduct]
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var data: [StoryData] = []
    @State private var template: StoryTemplate = .classic
    @State private var cta = true
    @State private var names = true
    @State private var removeBg = true
    @State private var page = 0
    @State private var cutting = 0
    @State private var busy = false
    @State private var share: [URL] = []
    @State private var editing = false
    @State private var moveBase: CGSize = .zero
    @State private var zoomBase: CGFloat = 1

    var body: some View {
        let inner = content
        if embedded { inner } else { NavigationStack { inner.toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } } } }
    }

    private var content: some View {
        VStack(spacing: 10) {
            if data.isEmpty { ProgressView().frame(maxHeight: .infinity) } else {
                TabView(selection: $page) {
                    ForEach(data.indices, id: \.self) { i in
                        GeometryReader { g in
                            let k = min(g.size.width / 1080, g.size.height / 1920)
                            StoryCanvas(data: data[i], template: template, cta: cta)
                                .scaleEffect(k, anchor: .topLeading)
                                .frame(width: 1080 * k, height: 1920 * k, alignment: .topLeading)
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                                .shadow(color: .black.opacity(0.15), radius: 18, y: 8)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .gesture(DragGesture().onChanged { v in
                                    data[i].shift = CGSize(width: moveBase.width + v.translation.width / k, height: moveBase.height + v.translation.height / k)
                                }.onEnded { _ in moveBase = data[i].shift })
                                .simultaneousGesture(MagnifyGesture().onChanged { v in
                                    data[i].zoom = min(2.6, max(0.4, zoomBase * v.magnification))
                                }.onEnded { _ in zoomBase = data[i].zoom })
                        }
                        .padding(.horizontal, 12)
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: data.count > 1 ? .always : .never))
                .onChange(of: page) { _, p in moveBase = data[p].shift; zoomBase = data[p].zoom }
                Text(([cutting > 0 ? "يشيل خلفية الصور…" : nil, "اسحب الصورة لتحريكها، وكبّرها بإصبعين"] + (data.count > 1 ? ["\(page + 1) من \(data.count)"] : [])).compactMap { $0 }.joined(separator: " · "))
                    .font(.ghSmall).foregroundStyle(GH.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(StoryTemplate.allCases) { t in
                            Button { template = t } label: {
                                VStack(spacing: 4) {
                                    StoryCanvas(data: data[min(page, data.count - 1)], template: t, cta: cta)
                                        .scaleEffect(50 / 1080, anchor: .topLeading)
                                        .frame(width: 50, height: 89, alignment: .topLeading)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(t == template ? GH.burgundy : GH.separator, lineWidth: t == template ? 2.5 : 1))
                                    Text(t.rawValue).font(Font_.plex(11.5, t == template ? .semibold : .regular)).foregroundStyle(t == template ? GH.burgundy : GH.secondary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(label: "شيل الخلفية", selected: removeBg) { removeBg.toggle(); cutAll() }
                        Chip(label: "اسم المنتج", selected: names) { names.toggle(); for i in data.indices { data[i].showName = names } }
                        Chip(label: "«اطلب من التطبيق»", selected: cta) { cta.toggle() }
                    }
                    .padding(.horizontal, 16)
                }
                HStack {
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(GH.secondary)
                    Slider(value: Binding(get: { data[page].zoom }, set: { data[page].zoom = $0; zoomBase = $0 }), in: 0.4...2.6).tint(GH.burgundy)
                    Button { data[page].zoom = 1; data[page].shift = .zero; zoomBase = 1; moveBase = .zero } label: { Image(systemName: "arrow.counterclockwise") }
                }
                .padding(.horizontal, 20)
                HStack(spacing: 10) {
                    PrimaryButton(title: data.count > 1 ? "حفظ الكل" : "حفظ / مشاركة", icon: "square.and.arrow.down", busy: busy) { export(all: true) }
                    if data.count > 1 {
                        Button { export(all: false) } label: {
                            Label("هذي بس", systemImage: "photo").font(.ghHeadline).frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(GH.card, in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain).disabled(busy)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
        .background(GH.bg)
        .navigationTitle("تصميم الستوري")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("تعديل الكلام") { editing = true }.disabled(data.isEmpty) } }
        .onAppear {
            guard data.isEmpty else { return }
            data = products.map { StoryData(brand: $0.brand, name: $0.name, price: $0.price, was: $0.was, url: $0.image) }
            cutAll()
        }
        .sheet(isPresented: $editing) { if !data.isEmpty { StoryTextEditor(d: $data[page]) } }
        .sheet(isPresented: Binding(get: { !share.isEmpty }, set: { if !$0 { share = [] } })) { ShareSheet(items: share) }
    }

    private func cutAll() {
        for i in data.indices {
            guard let u = data[i].url else { continue }
            cutting += 1
            Task {
                let img = await Cutout.load(u, removeBackground: removeBg)
                if i < data.count, img != nil { data[i].image = img }
                cutting -= 1
            }
        }
    }

    @MainActor private func export(all: Bool) {
        busy = true
        defer { busy = false }
        var urls: [URL] = []
        for i in (all ? Array(data.indices) : [page]) {
            let r = ImageRenderer(content: StoryCanvas(data: data[i], template: template, cta: cta))
            r.scale = 1
            if let img = r.uiImage, let png = img.pngData() {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("gh-story-\(Int(Date().timeIntervalSince1970))-\(i + 1).png")
                try? png.write(to: u)
                urls.append(u)
            }
        }
        share = urls
    }
}

struct StoryTextEditor: View {
    @Binding var d: StoryData
    @Environment(\.dismiss) private var dismiss
    @State private var brand = ""
    @State private var name = ""
    @State private var price = ""
    @State private var was = ""

    var body: some View {
        FormSheet(title: "تعديل الكلام", onSave: {
            d.brand = brand.trimmingCharacters(in: .whitespaces)
            d.name = name.trimmingCharacters(in: .whitespaces)
            d.price = Fmt.parseAmount(price) ?? d.price
            d.was = was.nilIfEmpty == nil ? nil : Fmt.parseAmount(was)
            dismiss()
        }) {
            Section {
                FieldRow(label: "البراند", text: $brand)
                FieldRow(label: "الاسم", text: $name)
                AmountRow(label: "السعر", text: $price)
                AmountRow(label: "قبل الخصم", text: $was)
            } footer: { Text("اترك «قبل الخصم» فاضي إذا ما عليه خصم.") }
        }
        .onAppear { brand = d.brand; name = d.name; price = storyPrice(d.price); was = d.was.map(storyPrice) ?? "" }
    }
}
