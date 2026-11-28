import SwiftUI
import PhotosUI

struct OrderDetailView: View {
    let orderId: String
    @EnvironmentObject var store: Store
    @Environment(\.openRoute) private var open
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size

    @State private var busy = false
    @State private var error: String?
    @State private var toast: String?
    @State private var itemSheet: OrderItem?
    @State private var purchaseItem: OrderItem?
    @State private var planItem: OrderItem?
    @State private var editItem: OrderItem?
    @State private var addItem = false
    @State private var addPayment = false
    @State private var delivery = false
    @State private var message: MsgTemplate?
    @State private var pickMessage = false
    @State private var askDelete = false
    @State private var askNotes = false
    @State private var askFee = false
    @State private var notesText = ""
    @State private var feeText = ""
    @State private var pickTrip = false
    @State private var photoFor: (OrderItem, String)?
    @State private var photoPick: PhotosPickerItem?
    @State private var showPicker = false
    @State private var viewPhoto: String?
    @State private var askSendAfter: (ItemStatus, String)?
    @State private var shareURL: URL?
    @State private var returnSheet = false

    var body: some View {
        if let o = store.order(orderId) {
            content(o)
        } else {
            EmptyState(icon: "doc.text", title: "الطلب غير موجود").ghPage()
        }
    }

    private func content(_ o: Order) -> some View {
        let wide = size == .regular
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summary(o)
                if o.activeItems.contains(where: { $0.status < .delivered }) { markAllChips(o) }
                quickReplyChips(o)
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) { itemsSection(o); shippedSection(o); deliverySection(o) }
                        VStack(spacing: 16) { paymentsSection(o); privateSection(o); historySection(o) }
                    }
                } else {
                    itemsSection(o)
                    shippedSection(o)
                    deliverySection(o)
                    historySection(o)
                    paymentsSection(o)
                    privateSection(o)
                }
            }
            .padding(16)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh() }
        .ghPage()
        .safeAreaInset(edge: .bottom) { bottomBar(o) }
        .navigationTitle(o.invoiceNo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if busy { ProgressView() } else { orderMenu(o) }
            }
        }
        .overlay(alignment: .top) { ToastView(text: $toast) }
        .sheet(item: $purchaseItem) { PurchaseFormView(item: $0) }
        .sheet(item: $planItem) { PlanFormView(item: $0) }
        .sheet(item: $editItem) { ItemFormView(orderId: o.id, item: $0) }
        .sheet(isPresented: $addItem) { ItemFormView(orderId: o.id) }
        .sheet(isPresented: $addPayment) { PaymentFormView(order: o) }
        .sheet(isPresented: $delivery) { DeliveryView(order: o) }
        .sheet(isPresented: $returnSheet) { ReturnView(order: o) }
        .sheet(item: $message) { MessageView(order: store.order(o.id) ?? o, template: $0) }
        .sheet(isPresented: $pickTrip) { TripPicker(current: o.tripId) { id in run { try await store.updateOrder(o.id, ["trip_id": id]) } } }
        .sheet(item: Binding(get: { viewPhoto.map { IdString(id: $0) } }, set: { viewPhoto = $0?.id })) { PhotoView(path: $0.id) }
        .sheet(item: Binding(get: { shareURL.map { IdURL(url: $0) } }, set: { shareURL = $0?.url })) { ShareSheet(items: [$0.url]) }
        .confirmationDialog("رسالة واتساب", isPresented: $pickMessage, titleVisibility: .visible) {
            ForEach(messageTemplates) { t in Button(t.title) { message = t } }
        }
        .confirmationDialog("حذف الطلب \(o.invoiceNo)؟", isPresented: $askDelete, titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                run { try await store.deleteOrder(o.id); dismiss() }
            }
        } message: { Text("بينحذف الطلب مع قطعه ودفعاته.") }
        .alert("ملاحظات الطلب", isPresented: $askNotes) {
            TextField("ملاحظات", text: $notesText)
            Button("إلغاء", role: .cancel) {}
            Button("حفظ") { run { try await store.updateOrder(o.id, ["notes": notesText.nilIfEmpty]) } }
        }
        .alert("رسوم التوصيل", isPresented: $askFee) {
            TextField("0", text: $feeText).keyboardType(.decimalPad)
            Button("إلغاء", role: .cancel) {}
            Button("حفظ") { run { try await store.updateOrder(o.id, ["delivery_fee": max(0, Fmt.parseAmount(feeText) ?? 0)]) } }
        }
        .alert(askSendAfter?.1 ?? "", isPresented: Binding(get: { askSendAfter != nil }, set: { if !$0 { askSendAfter = nil } })) {
            Button("لا", role: .cancel) {}
            Button("أرسل") {
                let title = askSendAfter?.0 == .arrived ? "وصل الطلب" : "خرج للتوصيل"
                message = messageTemplates.first { $0.title == title }
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $photoPick, matching: .images)
        .onChange(of: photoPick) { _, it in
            guard let it, let target = photoFor else { return }
            photoPick = nil
            run(done: "تم حفظ الصورة") {
                guard let raw = try await it.loadTransferable(type: Data.self), let img = UIImage(data: raw),
                      let data = img.resizedJPEG(maxSide: 1600, quality: 0.8) else { return }
                try await store.uploadItemPhoto(target.0, kind: target.1, data: data)
            }
        }
        .errorAlert($error)
    }

    // MARK: summary

    private func summary(_ o: Order) -> some View {
        let c = store.customer(o.customerId)
        let st = o.overallStatus
        var sub = [Fmt.date(o.createdAt)]
        if o.fromStore { sub.append(o.sourceLabel) }
        if o.paidOnline { sub.append("مدفوع أونلاين") }
        if let t = store.trip(o.tripId) { sub.append(t.name) } else if let t = o.trip { sub.append(t) }
        return Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Button { if let c { open(.customer(c.id)) } } label: {
                    HStack(spacing: 10) {
                        Avatar(name: c?.name ?? "")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c?.name ?? "—").font(.ghHeadline).foregroundStyle(GH.label)
                            Text(sub.joined(separator: " · ")).font(.ghSub).foregroundStyle(GH.secondary)
                        }
                        Spacer()
                        StatusBadge(status: st)
                    }
                }.buttonStyle(.plain)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading) {
                        Text("الإجمالي").font(.ghSub).foregroundStyle(GH.secondary)
                        Text(Fmt.omr(o.total)).font(Font_.plex(24, .bold).monospacedDigit())
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("المتبقي").font(.ghSub).foregroundStyle(GH.secondary)
                        Text(Fmt.omr(o.remaining)).font(Font_.plex(18, .semibold).monospacedDigit())
                            .foregroundStyle(o.hasBalance ? GH.red : GH.green)
                    }
                }
                if let n = o.notes { Text(n).font(.ghSub).foregroundStyle(GH.secondary) }
            }
        }
    }

    private func markAllChips(_ o: Order) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([ItemStatus.purchased, .arrived, .outForDelivery, .delivered], id: \.self) { s in
                    if o.activeItems.contains(where: { $0.status < s }) {
                        Chip(label: "الكل: \(s.actionLabel)", selected: false) { markAll(o, s) }.disabled(busy)
                    }
                }
            }
        }
    }

    private func quickReplyChips(_ o: Order) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(quickReplies) { r in
                    if !r.needsPayLink || o.hasBalance {
                        Chip(label: r.label, selected: false) { quickReply(o, r) }.disabled(busy)
                    }
                }
            }
        }
    }

    private func bottomBar(_ o: Order) -> some View {
        HStack(spacing: 10) {
            Button { run { shareURL = try InvoicePDF.make(o, customer: store.customer(o.customerId), settings: store.settings) } } label: {
                Label("الفاتورة", systemImage: "doc.richtext").font(.ghHeadline).frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(GH.card, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(GH.border))
            }.buttonStyle(.plain).disabled(busy)
            PrimaryButton(title: "واتساب", icon: "bubble.left.fill") { pickMessage = true }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func orderMenu(_ o: Order) -> some View {
        Menu {
            Button { printWaybill(o) } label: { Label("طباعة البوليصة", systemImage: "barcode") }
            Button { pickTrip = true } label: { Label("الرحلة", systemImage: "airplane") }
            Button { feeText = o.deliveryFee == 0 ? "" : numText(o.deliveryFee, digits: 3); askFee = true } label: { Label("رسوم التوصيل", systemImage: "car") }
            Button { notesText = o.notes ?? ""; askNotes = true } label: { Label("ملاحظات الطلب", systemImage: "note.text") }
            if o.hasBalance {
                Button { payLink(o, copy: false) } label: { Label("إرسال رابط الدفع (أموال)", systemImage: "creditcard") }
                Button { payLink(o, copy: true) } label: { Label("نسخ رابط الدفع", systemImage: "doc.on.doc") }
            }
            if o.trackingToken != nil {
                Button { UIPasteboard.general.string = trackingLink(o); toast = "نسخت رابط التتبّع" } label: { Label("نسخ رابط التتبّع", systemImage: "link") }
            }
            if !o.activeItems.isEmpty { Button { returnSheet = true } label: { Label("إرجاع قطع…", systemImage: "arrow.uturn.left") } }
            Divider()
            Button(role: .destructive) { askDelete = true } label: { Label("حذف الطلب", systemImage: "trash") }
        } label: { Image(systemName: "ellipsis.circle") }
    }

    // MARK: sections

    private func itemsSection(_ o: Order) -> some View {
        Section_(header: "القطع", trailing: AnyView(Button { addItem = true } label: { Label("إضافة", systemImage: "plus").font(.ghSmall) })) {
            if o.items.isEmpty { Tile("ما في قطع", showChevron: false) }
            ForEach(Array(o.items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { RowDivider() }
                itemRow(o, item)
            }
        }
    }

    private func itemRow(_ o: Order, _ i: OrderItem) -> some View {
        let cancelled = i.status == .cancelled
        return HStack(alignment: .top, spacing: 12) {
            if let p = i.photoPath { Thumb(path: p) }
            VStack(alignment: .leading, spacing: 3) {
                if let b = i.brand { Text(b.uppercased()).font(Font_.plex(11.5, .semibold)).tracking(0.8).foregroundStyle(GH.gold) }
                HStack {
                    Text(i.name).font(.ghHeadline).foregroundStyle(cancelled ? GH.tertiary : GH.label).strikethrough(cancelled)
                    Spacer()
                    Text(Fmt.omr(i.price)).font(.ghMoney)
                }
                if let d = i.details { Text(d).font(.ghSub).foregroundStyle(GH.secondary) }
                if let l = i.listPrice, let c = i.listCurrency {
                    Text("السعر \(Fmt.money(l, c))" + ((i.commissionPct ?? 0) > 0 ? " + عمولة \(numText(i.commissionPct!, digits: 1))٪" : ""))
                        .font(.ghSmall).foregroundStyle(GH.blue)
                }
                if i.costAmount == nil && i.hasPlan {
                    Text((["الخطة"] + [i.planStore, i.planPlace?.label].compactMap { $0 }
                          + (i.estCost != nil && i.estCurrency != nil ? ["تقريباً \(Fmt.money(i.estCost!, i.estCurrency!))"] : []))
                        .joined(separator: " · ")).font(.ghSmall).foregroundStyle(GH.burgundy)
                }
                if let cost = i.costAmount {
                    Text((["شراء \(Fmt.money(cost, i.costCurrency ?? ""))"] + [i.costOmr.map { "≈ \(Fmt.omr($0))" }, i.purchasePlace?.label].compactMap { $0 })
                        .joined(separator: " · ")).font(.ghSmall).foregroundStyle(GH.secondary)
                }
                if i.hasTaxFree {
                    let color = i.taxFreeReceived ? GH.green : GH.amber
                    let amount = Fmt.money(i.taxFreeAmount, i.costCurrency ?? "")
                    Button {
                        run(done: i.taxFreeReceived ? "رجّعته: ما استلمته" : "استلمت التاكس فري ✓") { try await store.setTaxFreeReceived(i.id, !i.taxFreeReceived) }
                    } label: {
                        Label(i.taxFreeReceived ? "تاكس فري \(amount) · استلمته" : "تاكس فري \(amount) · اضغط إذا استلمته",
                              systemImage: i.taxFreeReceived ? "checkmark.circle.fill" : "circle")
                            .font(.ghSmall.weight(.semibold)).foregroundStyle(color)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.45)))
                    }.buttonStyle(.plain).padding(.top, 4)
                }
                HStack(spacing: 8) {
                    StatusBadge(status: i.status)
                    if !cancelled { StepDots(index: i.status.index) }
                    if i.receiptPath != nil { Image(systemName: "doc.text.viewfinder").font(.system(size: 14)).foregroundStyle(GH.secondary) }
                    Spacer()
                    if let next = i.status.next {
                        Button(next.actionLabel) { advance(i, next) }
                            .font(Font_.plex(13.5, .semibold)).foregroundStyle(GH.burgundy)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(GH.panel, in: RoundedRectangle(cornerRadius: 8))
                            .buttonStyle(.plain).disabled(busy)
                    }
                    itemMenu(o, i)
                }
                .padding(.top, 5)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    private func itemMenu(_ o: Order, _ i: OrderItem) -> some View {
        Menu {
            if let next = i.status.next { Button(next.actionLabel) { advance(i, next) } }
            if i.status == .requested {
                Button(i.hasPlan ? "تعديل الخطة (وين وبكم تقريباً)" : "وين بشتريها وبكم تقريباً") { planItem = i }
            }
            Button(i.costAmount == nil ? "تسجيل الشراء (السعر والمكان)" : "تعديل بيانات الشراء") { purchaseItem = i }
            if i.hasTaxFree {
                Button(i.taxFreeReceived ? "التاكس فري ما استلمته" : "استلمت التاكس فري") { run { try await store.setTaxFreeReceived(i.id, !i.taxFreeReceived) } }
            }
            photoMenu(i, kind: "photo", path: i.photoPath, add: "إضافة صورة للقطعة", title: "صورة القطعة")
            photoMenu(i, kind: "receipt", path: i.receiptPath, add: "إضافة صورة الإيصال", title: "صورة الإيصال")
            Button("تعديل القطعة") { editItem = i }
            Menu("تغيير الحالة…") {
                ForEach(ItemStatus.allCases.filter { $0 != i.status }, id: \.self) { s in
                    Button(s.label, role: s == .cancelled ? .destructive : nil) { advance(i, s) }
                }
            }
            Divider()
            Button("حذف القطعة", role: .destructive) { run { try await store.deleteItem(i.id) } }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(GH.secondary)
                .frame(width: 30, height: 30).contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func photoMenu(_ i: OrderItem, kind: String, path: String?, add: String, title: String) -> some View {
        if let path {
            Menu(title) {
                Button("عرض") { viewPhoto = path }
                Button("تغيير") { photoFor = (i, kind); showPicker = true }
                Button("حذف الصورة", role: .destructive) { run { try await store.removeItemPhoto(i, kind: kind) } }
            }
        } else {
            Button(add) { photoFor = (i, kind); showPicker = true }
        }
    }

    @ViewBuilder
    private func shippedSection(_ o: Order) -> some View {
        if o.items.contains(where: { $0.status == .purchased }) {
            Section_(header: nil, footer: "يطلع للعميل في صفحة التتبّع كخطوة «في الطريق لعُمان».") {
                if o.events.contains(where: { $0.type == "shipped" }) {
                    Tile("في الطريق لعُمان ✓", showChevron: false) { IconBox(icon: "paperplane.fill", color: GH.teal) }
                } else {
                    Menu {
                        Button("من أوروبا") { shipped(o, "من أوروبا") }
                        Button("من دبي") { shipped(o, "من دبي") }
                        Button("من مكان ثاني") { shipped(o, nil) }
                    } label: {
                        Tile("شحنّا القطع لعُمان", subtitle: "اضغط لما تطلع القطع من البوتيك أو المدينة") { IconBox(icon: "paperplane.fill", color: GH.teal) }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func deliverySection(_ o: Order) -> some View {
        let m = o.deliveryMethod
        let courier = m?.isCourier == true
        let title: String = courier
            ? "شحن مع \(m!.carrier.label)\(m!.toBranch ? " · من الفرع" : " · للبيت")"
            : (store.driver(o.driverId)?.name ?? "\(m?.label ?? "التوصيل") · أسند لمندوب")
        var sub: String? = nil
        if courier {
            sub = o.carrierTracking == nil ? "أضف رابط التتبّع" : (o.carrierIsLink ? "رابط التتبّع محفوظ ✓" : "رقم الشحنة \(o.carrierTracking!)")
        } else if o.driverId != nil {
            var parts: [String] = []
            if o.deliveryFee > 0 { parts.append(o.deliveryCollect ? "يحصّل التوصيل \(Fmt.omr(o.deliveryFee))" : "التوصيل مدفوع") }
            if let a = o.deliveryAddress { parts.append(a) }
            sub = parts.joined(separator: " · ")
        }
        return Section_(header: "التوصيل", trailing: AnyView(Button { printWaybill(o) } label: { Label("البوليصة", systemImage: "barcode").font(.ghSmall) })) {
            Button { delivery = true } label: {
                Tile(title: title, subtitle: sub) { IconBox(icon: "car.fill", color: o.driverStatus?.color ?? GH.tertiary) } trailing: {
                    if let ds = o.driverStatus { Badge(ds.label, color: ds.color) }
                }
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func historySection(_ o: Order) -> some View {
        if !o.events.isEmpty {
            Section_(header: "سجل الطلب") {
                ForEach(Array(o.events.reversed().prefix(12).enumerated()), id: \.offset) { i, e in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 12) {
                        IconBox(icon: e.icon, color: e.color, size: 28)
                        VStack(alignment: .leading) {
                            Text(e.label).font(.ghBody)
                            if let n = e.note { Text(n).font(.ghSmall).foregroundStyle(GH.secondary) }
                        }
                        Spacer()
                        if let at = e.at { Text(Fmt.dateTime(at)).font(.ghSmall).foregroundStyle(GH.secondary) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                }
            }
        }
    }

    private func paymentsSection(_ o: Order) -> some View {
        Section_(header: "الدفعات", trailing: AnyView(Button { addPayment = true } label: { Label("دفعة", systemImage: "plus").font(.ghSmall) })) {
            ForEach(o.payments) { p in
                Tile(p.amount < 0 ? "استرجاع \(Fmt.omr(-p.amount))" : Fmt.omr(p.amount),
                     subtitle: ([Fmt.date(p.paidOn)] + [p.method, p.note].compactMap { $0 }).joined(separator: " · "), showChevron: false) {
                    IconBox(icon: p.amount < 0 ? "arrow.uturn.left" : "banknote", color: p.amount < 0 ? GH.amber : GH.green)
                }
                .contextMenu { Button("حذف الدفعة", role: .destructive) { run { try await store.deletePayment(p.id) } } }
                RowDivider()
            }
            KV("مجموع القطع", Fmt.omr(o.itemsTotal))
            KV("التوصيل", Fmt.omr(o.deliveryFee))
            if o.tax > 0 { KV("الضريبة", Fmt.omr(o.tax)) }
            if o.discount > 0 { KV(o.discountLabel ?? "خصم", "- \(Fmt.omr(o.discount))", color: GH.green) }
            KV("الإجمالي", Fmt.omr(o.total), strong: true)
            KV("المدفوع", Fmt.omr(o.paid), color: GH.green)
            KV("المتبقي", Fmt.omr(o.remaining), strong: true, color: o.hasBalance ? GH.red : GH.green)
        }
    }

    private func privateSection(_ o: Order) -> some View {
        Section_(header: "خاص بك (ما يطلع في الفاتورة)") {
            KV("حوّل لك العميل", Fmt.omr(o.paid))
            KV("دفعت عن قطعه", Fmt.omr(o.costOmr))
            KV("رصيده الحالي عندك", Fmt.omr(o.customerBalance), strong: true, color: o.customerBalance < -0.0005 ? GH.red : GH.green)
            if o.costOmr > 0 { KV("ربحك التقديري", Fmt.omr(o.itemProfit), color: GH.burgundy) }
            ForEach(o.taxFreePending.sorted { $0.key < $1.key }, id: \.key) { e in
                KV("تاكس فري باقي تستلمه", Fmt.money(e.value, e.key), color: GH.amber)
            }
        }
    }

    // MARK: actions

    private func run(done: String? = nil, _ action: @escaping () async throws -> Void) {
        Task {
            busy = true
            defer { busy = false }
            do {
                try await action()
                if let done { toast = done }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func advance(_ i: OrderItem, _ s: ItemStatus) {
        if s == .purchased && i.costAmount == nil { purchaseItem = i; return }
        run(done: s.label) { try await store.setItemsStatus([i], s) }
    }

    private func markAll(_ o: Order, _ s: ItemStatus) {
        let targets = o.activeItems.filter { $0.status < s }
        guard !targets.isEmpty else { return }
        if s == .purchased, let first = targets.first(where: { $0.costAmount == nil }) {
            let priced = targets.filter { $0.costAmount != nil }
            run { if !priced.isEmpty { try await store.setItemsStatus(priced, s) } }
            purchaseItem = first
            return
        }
        run(done: "تم: \(s.label)") {
            try await store.setItemsStatus(targets, s)
            if s == .arrived { askSendAfter = (s, "ترسل رسالة إن الطلب وصل؟") }
            if s == .outForDelivery { askSendAfter = (s, "ترسل رسالة إن الطلب خرج للتوصيل؟") }
        }
    }

    private func shipped(_ o: Order, _ from: String?) {
        run(done: "تم، والعميل يشوفها في التتبّع") { try await store.markShipped(o.id, from: from) }
    }

    private func payLink(_ o: Order, copy: Bool) {
        run {
            let url = try await store.orderPayLink(o.id)
            if copy { UIPasteboard.general.string = url; toast = "نسخت رابط الدفع" } else { message = payLinkTemplate(url) }
        }
    }

    private func quickReply(_ o: Order, _ r: QuickReply) {
        run {
            var url: String? = nil
            if r.needsPayLink { url = try await store.orderPayLink(o.id) }
            let c = store.customer(o.customerId)
            if let link = whatsappURL(c?.phone, text: r.build(o, c, url)) { openURL(link) } else { error = "ما في رقم للعميل" }
        }
    }

    private func printWaybill(_ o: Order) {
        run {
            try await WaybillPDF.print(o, customer: store.customer(o.customerId), settings: store.settings, driverName: store.driver(o.driverId)?.name)
            try await store.markLabelPrinted(o.id)
        }
    }
}

/// Five little dots showing how far an item has got.
struct StepDots: View {
    let index: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { k in
                Circle().fill(k <= index ? GH.burgundy : GH.separator).frame(width: 6, height: 6)
            }
        }
    }
}

struct IdString: Identifiable { let id: String }
struct IdURL: Identifiable { let url: URL; var id: String { url.absoluteString } }

/// A short message at the top that hides by itself.
struct ToastView: View {
    @Binding var text: String?
    var body: some View {
        if let t = text {
            Text(t).font(.ghSub.weight(.medium)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(GH.burgundyDeep.opacity(0.95), in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: t) { try? await Task.sleep(nanoseconds: 2_000_000_000); withAnimation { text = nil } }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Full-size private photo.
struct PhotoView: View {
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var url: URL?
    var body: some View {
        NavigationStack {
            AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
                .task { url = try? await URL(string: Store.shared.photoUrl(path)) }
        }
    }
}
