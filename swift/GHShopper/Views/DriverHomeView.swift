import SwiftUI
import PhotosUI

/// The signed-in driver's orders (only theirs, without prices).
@MainActor
final class DriverData: ObservableObject {
    static let shared = DriverData()
    @Published var orders: [DriverOrder] = []
    @Published var account: DriverAccount?
    @Published var ready = false
    @Published var error: String?

    func refresh() async {
        Task { if let r = try? await Api.shared.get("/ps/driver/account") { account = DriverAccount(j: J(r)) } }
        do {
            orders = J(try await Api.shared.get("/ps/driver/orders"))["orders"].array.map(DriverOrder.init)
            error = nil
        } catch { self.error = error.localizedDescription }
        ready = true
    }

    func setStatus(_ o: DriverOrder, _ s: DriverStatus, photo: Data? = nil) async throws {
        if let photo {
            try await Api.shared.upload("/ps/driver/orders/\(o.id)", field: "photo", data: photo, fields: ["status": s.rawValue])
        } else {
            try await Api.shared.post("/ps/driver/orders/\(o.id)", ["status": s.rawValue])
        }
        await refresh()
    }
}

struct DriverHomeView: View {
    let name: String
    @EnvironmentObject var api: Api
    @StateObject private var data = DriverData.shared
    @State private var tab = 0
    @State private var scanning = false
    @State private var path: [String] = []
    @State private var error: String?
    @State private var toast: String?
    @State private var askLogout = false

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "صباح الخير" : (h < 18 ? "مساء الخير" : "مساء النور")
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: String.self) { DriverOrderView(orderId: $0) }
        }
        .environmentObject(data)
    }

    private var content: some View {
        let open = data.orders.filter { !$0.isDone }
        let done = data.orders.filter(\.isDone)
        let collect = open.reduce(0) { $0 + $1.toCollect }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(greeting) \(name)").font(.ghTitle)
                        Text(Fmt.date(Date())).font(.ghSub).foregroundStyle(GH.secondary)
                    }
                    Spacer()
                    Image("Logo").resizable().scaledToFit().frame(height: 44)
                }
                HStack(spacing: 10) {
                    StatCard(icon: "car.fill", label: "للتوصيل الحين", value: "\(open.count)", hero: true)
                    StatCard(icon: "banknote.fill", color: GH.amber, label: "تحصّل اليوم", value: Fmt.omr(collect))
                }
                if let acc = data.account {
                    Button { tab = 2 } label: {
                        Card(padding: 12) {
                            HStack(spacing: 10) {
                                IconBox(icon: acc.net >= 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill", color: acc.net >= 0 ? GH.amber : GH.green)
                                Text(abs(acc.net) < 0.0005 ? "حسابك معنا صافي ✓" : (acc.net > 0 ? "عندك لنا \(Fmt.omr(acc.net))" : "لك عندنا \(Fmt.omr(-acc.net))"))
                                    .font(.ghHeadline).foregroundStyle(GH.label)
                                Spacer()
                                Text("حسابي").foregroundStyle(GH.burgundy)
                            }
                        }
                    }.buttonStyle(.plain)
                }
                Picker("", selection: $tab) {
                    Text("الحالية (\(open.count))").tag(0); Text("السابقة").tag(1); Text("حسابي").tag(2)
                }.pickerStyle(.segmented)
                if !data.ready {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else if let e = data.error, data.orders.isEmpty, tab == 0 {
                    EmptyState(icon: "wifi.exclamationmark", title: "ما قدرنا نحمّل الطلبات", message: e)
                } else if tab == 0 {
                    if open.isEmpty {
                        EmptyState(icon: "shippingbox", title: "ما عندك توصيلات الحين", message: "امسح بوليصة الطلب عشان تستلمه، أو اسحب لتحت عشان تحدّث.")
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                            ForEach(open) { o in
                                Button { path.append(o.id) } label: { DeliveryCard(o: o) }.buttonStyle(.plain)
                            }
                        }
                    }
                } else if tab == 1 {
                    pastTab(done)
                } else {
                    moneyTab
                }
            }
            .padding(16)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await data.refresh() }
        .ghPage()
        .navigationTitle("توصيلاتي")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("خروج") { askLogout = true } } }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "امسح بوليصة واستلم الطلب", icon: "qrcode.viewfinder") { scanning = true }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity).background(.bar)
        }
        .sheet(isPresented: $scanning) { DriverScanSheet { code in Task { await scan(code) } } }
        .overlay(alignment: .top) { ToastView(text: $toast) }
        .confirmationDialog("تسجيل خروج؟", isPresented: $askLogout, titleVisibility: .visible) {
            Button("خروج", role: .destructive) { data.orders = []; data.account = nil; data.ready = false; api.logout() }
        }
        .task { if !data.ready { await data.refresh() } }
        .errorAlert($error)
    }

    @ViewBuilder
    private func pastTab(_ done: [DriverOrder]) -> some View {
        let past = data.account?.recent ?? []
        if data.account == nil && !done.isEmpty {
            Section_(header: "المسلّمة · \(done.count)") {
                ForEach(done) { o in
                    Button { path.append(o.id) } label: {
                        Tile(o.customerName, subtitle: [Fmt.date(o.deliveredAt), o.customerCity ?? o.invoiceNo].joined(separator: " · ")) { Avatar(name: o.customerName, size: 34) }
                    }.buttonStyle(.plain)
                }
            }
        } else if past.isEmpty {
            EmptyState(icon: "checkmark.seal", title: "ما سلّمت شي للحين")
        } else {
            Section_(header: "سلّمتها") {
                ForEach(Array(past.enumerated()), id: \.element.id) { i, d in
                    if i > 0 { RowDivider() }
                    if data.orders.contains(where: { $0.id == d.id }) {
                        Button { path.append(d.id) } label: { PastDeliveryTile(d: d) }.buttonStyle(.plain)
                    } else { PastDeliveryTile(d: d) }
                }
            }
        }
    }

    @ViewBuilder
    private var moneyTab: some View {
        if let acc = data.account {
            DriverBalanceCard(a: acc)
            Section_(header: "هالشهر") {
                KV("توصيلاتك", "\(acc.monthDeliveries)")
                KV("أجرتك", Fmt.omr(acc.monthEarned))
                if acc.rate > 0 { KV("لكل توصيلة", Fmt.omr(acc.rate)) }
            }
            Section_(header: "من البداية") {
                KV("حصّلت من العملاء", Fmt.omr(acc.collected))
                KV("سلّمت لنا", Fmt.omr(acc.handed))
                KV("أجرتك كلها", Fmt.omr(acc.earned))
                KV("حوّلنا لك", Fmt.omr(acc.paid))
            }
            if !acc.entries.isEmpty {
                Section_(header: "التسليم والتحويلات") {
                    ForEach(Array(acc.entries.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { RowDivider() }
                        DriverEntryTile(e: e)
                    }
                }
            }
        } else {
            EmptyState(icon: "banknote", title: "الحساب يتحمّل…")
        }
    }

    /// Pick-up: scanning the label hands the parcel to this driver.
    private func scan(_ code: String) async {
        do {
            let r = J(try await Api.shared.post("/ps/driver/scan", ["code": code]))
            await data.refresh()
            toast = r["status"].string == "delivered" ? "الطلب متسلّم من قبل" : "استلمت الطلب ✓"
            if let id = r["id"].string { path.append(id) }
        } catch { self.error = error.localizedDescription }
    }
}

/// One delivery waiting: customer, where, what to collect.
struct DeliveryCard: View {
    let o: DriverOrder
    var body: some View {
        let picked = o.status == .picked
        let collect = o.toCollect > 0
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Avatar(name: o.customerName, size: 40)
                    VStack(alignment: .leading) {
                        Text(o.customerName).font(.ghHeadline).foregroundStyle(GH.label)
                        Text([o.customerCity ?? "", "\(o.items.count) قطعة", o.waybillNo ?? o.invoiceNo].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.ghSub).foregroundStyle(GH.secondary)
                    }
                    Spacer()
                    Badge(picked ? "معك" : "جديد", color: picked ? GH.amber : GH.blue)
                }
                if let a = o.address {
                    Label(a.replacing(#/https?:\/\/\S+/#, with: "").trimmingCharacters(in: .whitespaces), systemImage: "location.fill")
                        .font(.ghSub).foregroundStyle(GH.secondary).lineLimit(2)
                }
                Label(collect ? "حصّل \(Fmt.omr(o.toCollect))" : "مدفوع، لا تحصّل شي", systemImage: collect ? "banknote.fill" : "checkmark.seal.fill")
                    .font(Font_.plex(14, .semibold)).foregroundStyle(collect ? Color(hex: 0xFFB36200) : GH.green)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background((collect ? GH.amber : GH.green).opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

struct DriverScanSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manual = ""
    @State private var done = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                CodeScanner { c in
                    guard !done else { return }
                    done = true
                    dismiss()
                    onCode(c)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
                HStack {
                    TextField("أو اكتب رقم البوليصة", text: $manual).textFieldStyle(.roundedBorder)
                    Button("استلام") { dismiss(); onCode(manual) }.buttonStyle(.borderedProminent).disabled(manual.isEmpty)
                }
            }
            .padding(16)
            .navigationTitle("امسح البوليصة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
    }
}

// MARK: - One delivery

struct DriverOrderView: View {
    let orderId: String
    @EnvironmentObject var data: DriverData
    @EnvironmentObject var api: Api
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?
    @State private var toast: String?
    @State private var camera = false
    @State private var library = false
    @State private var pickPhoto: PhotosPickerItem?
    @State private var askSource = false
    @State private var photo: Data?
    @State private var askCollected = false
    @State private var templates = false

    var body: some View {
        if let o = data.orders.first(where: { $0.id == orderId }) { content(o) } else {
            EmptyState(icon: "shippingbox", title: "الطلب مب موجود").ghPage()
        }
    }

    private func content(_ o: DriverOrder) -> some View {
        let phone = Fmt.waPhone(o.customerPhone)
        let collect = o.toCollect > 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(o.waybillNo ?? o.invoiceNo).font(.ghSub).foregroundStyle(GH.secondary)
                    Spacer()
                    if let s = o.status { Badge(s.label, color: s.color) }
                }
                HStack(spacing: 12) {
                    Image(systemName: collect ? "banknote.fill" : "checkmark.seal.fill").font(.system(size: 28)).foregroundStyle(.white)
                    Text(collect ? "حصّل \(Fmt.omr(o.toCollect)) عند التسليم\(o.isCod ? " (قيمة الطلب)" : "")" : "التوصيل مدفوع، لا تحصّل شي")
                        .font(Font_.plex(17, .bold)).foregroundStyle(.white)
                    Spacer()
                }
                .padding(16)
                .background(collect ? Color(hex: 0xFFD9480F) : Color(hex: 0xFF13795B), in: RoundedRectangle(cornerRadius: 18))
                Section_(header: nil) {
                    if let phone {
                        Button { openURL("tel:+\(phone)") } label: { Tile("اتصال", value: o.customerPhone) { IconBox(icon: "phone.fill", color: GH.green) } }.buttonStyle(.plain)
                        RowDivider()
                        Button { templates = true } label: {
                            Tile("رسائل جاهزة للعميل", subtitle: "في الطريق، وصلت، ما رديت…") { IconBox(icon: "text.bubble.fill", color: Color(hex: 0xFF25D366)) }
                        }.buttonStyle(.plain)
                        RowDivider()
                        Button { openURL("https://wa.me/\(phone)") } label: { Tile("واتساب") { IconBox(icon: "bubble.left.fill", color: Color(hex: 0xFF25D366)) } }.buttonStyle(.plain)
                        RowDivider()
                    }
                    Button { maps(o.address ?? o.customerCity ?? "") } label: {
                        Tile(o.address ?? o.customerCity ?? "ما في عنوان", subtitle: o.address != nil ? o.customerCity : nil) { IconBox(icon: "location.fill", color: GH.blue) }
                    }.buttonStyle(.plain).disabled(o.address == nil && o.customerCity == nil)
                }
                if let n = o.note {
                    Section_(header: "ملاحظة") { Text(n).padding(16).frame(maxWidth: .infinity, alignment: .leading) }
                }
                Section_(header: "القطع · \(o.items.count)") {
                    ForEach(Array(o.items.enumerated()), id: \.offset) { i, it in
                        if i > 0 { RowDivider() }
                        Tile(it.brand.map { "\($0) · \(it.name)" } ?? it.name, subtitle: it.details, showChevron: false) { IconBox(icon: "bag.fill", color: GH.gold) }
                    }
                }
                if let u = o.photoUrl {
                    Section_(header: "صورة التسليم") {
                        AsyncImage(url: URL(string: u)) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                            .clipShape(RoundedRectangle(cornerRadius: 12)).padding(12)
                        Tile("تم التسليم", value: Fmt.date(o.deliveredAt), showChevron: false)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .ghPage()
        .navigationTitle(o.customerName)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !o.isDone {
                Group {
                    if o.status == .picked {
                        PrimaryButton(title: "تم التسليم", icon: "camera.fill", busy: busy) { askSource = true }
                    } else {
                        PrimaryButton(title: "استلمت الطلب، طالع أوصله", icon: "car.fill", busy: busy) { picked(o) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 600).frame(maxWidth: .infinity).background(.bar)
            }
        }
        .confirmationDialog("صورة التسليم", isPresented: $askSource, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("الكاميرا") { camera = true } }
            Button("من الصور") { library = true }
        } message: { Text("صوّر الطلب مع الزبون أو عند الباب") }
        .fullScreenCover(isPresented: $camera) { CameraPicker { img in got(img, o) }.ignoresSafeArea() }
        .photosPicker(isPresented: $library, selection: $pickPhoto, matching: .images)
        .onChange(of: pickPhoto) { _, it in
            guard let it else { return }
            pickPhoto = nil
            Task { if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { got(img, o) } }
        }
        .alert("حصّلت \(Fmt.omr(o.toCollect))؟", isPresented: $askCollected) {
            Button("لا", role: .cancel) { photo = nil }
            Button("إي حصّلتها") { deliver(o) }
        } message: { Text("المبلغ من الزبون.") }
        .confirmationDialog("رسالة للعميل", isPresented: $templates, titleVisibility: .visible) {
            ForEach(messages(o), id: \.0) { m in Button(m.0) { if let p = phone { send(p, m.1) } } }
        } message: { Text("تنفتح في واتساب، وتقدر تعدّلها قبل الإرسال") }
        .overlay(alignment: .top) { ToastView(text: $toast) }
        .errorAlert($error)
    }

    private func got(_ img: UIImage, _ o: DriverOrder) {
        photo = img.resizedJPEG(maxSide: 1600, quality: 0.75)
        if o.toCollect > 0 { askCollected = true } else { deliver(o) }
    }

    private func picked(_ o: DriverOrder) {
        Task {
            busy = true
            defer { busy = false }
            do { try await data.setStatus(o, .picked); toast = "بالتوفيق 🚗" } catch { self.error = error.localizedDescription }
        }
    }

    private func deliver(_ o: DriverOrder) {
        Task {
            busy = true
            defer { busy = false }
            do {
                try await data.setStatus(o, .delivered, photo: photo)
                photo = nil
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func maps(_ address: String) {
        if let r = address.range(of: #"https?://\S+"#, options: .regularExpression) { openURL(String(address[r])) }
        else { openURL("https://maps.apple.com/?q=\(address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") }
    }

    private func send(_ phone: String, _ text: String) {
        openURL("https://wa.me/\(phone)?text=\(text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
    }

    /// Ready-made WhatsApp messages from the driver to the customer.
    private func messages(_ o: DriverOrder) -> [(String, String)] {
        let m = o.customerIsMale
        func g(_ f: String, _ male: String) -> String { m ? male : f }
        let first = o.customerName.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let me = api.session?.name ?? "المندوب"
        let pay = o.toCollect > 0 ? "\nالمبلغ \(Fmt.omr(o.toCollect)) يندفع عند الاستلام." : ""
        return [
            ("أنا في الطريق 🚗", "هلا \(first) 👋\nمعك \(me) مندوب GH Shopper.\n\(g("طلبكِ", "طلبك")) في الطريق \(g("إليكِ", "إليك"))، بوصل خلال حوالي ٢٠ دقيقة إن شاء الله.\(pay)"),
            ("وصلت عند الموقع 📍", "هلا \(first)، وصلت عند موقع\(g("كِ", "ك")) 📍\nأنا تحت مع \(g("طلبكِ", "طلبك")) من GH Shopper.\(pay)"),
            ("ما رد على الاتصال 📞", "هلا \(first)، حاولت أتصل \(g("فيكِ", "فيك")) بخصوص توصيل \(g("طلبكِ", "طلبك")) من GH Shopper.\nمتى يناسب\(g("كِ", "ك")) أوصله؟"),
            ("أبي الموقع على الخريطة 🗺️", "هلا \(first)، معك \(me) مندوب GH Shopper.\nممكن \(g("ترسلين", "ترسل")) لي موقع\(g("كِ", "ك")) على الخريطة عشان أوصل \(g("طلبكِ", "طلبك"))؟"),
            ("نأجل التوصيل ⏰", "هلا \(first)، معك \(me) من GH Shopper.\nبنأجل توصيل \(g("طلبكِ", "طلبك")) لوقت ثاني، \(g("تبين", "تبي")) اليوم ولا بكرة؟"),
            ("تم التسليم ✨", "شكراً \(first) 🤍\nتم تسليم \(g("طلبكِ", "طلبك")) من GH Shopper، إن شاء الله \(g("يعجبكِ", "يعجبك")).")
        ]
    }
}

/// The camera, returning one photo.
struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onPick(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
