import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

/// Renders SwiftUI pages into one PDF file.
@MainActor
enum PDFMaker {
    static func render(pages: [AnyView], size: CGSize, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ApiError(message: "ما قدرنا نسوي الملف") }
        for page in pages {
            let r = ImageRenderer(content: page
                .frame(width: size.width, height: size.height)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.colorScheme, .light))
            r.proposedSize = ProposedViewSize(size)
            ctx.beginPDFPage(nil)
            r.render { _, draw in draw(ctx) }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }
}

enum Codes {
    static func qr(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        f.correctionLevel = "M"
        return image(f.outputImage, scale: 10)
    }
    static func code128(_ s: String) -> UIImage? {
        let f = CIFilter.code128BarcodeGenerator()
        f.message = Data(s.utf8)
        f.quietSpace = 0
        return image(f.outputImage, scale: 4)
    }
    private static func image(_ img: CIImage?, scale: CGFloat) -> UIImage? {
        guard let img = img?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cg = CIContext().createCGImage(img, from: img.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private func pf(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font { Font_.plex(size, w) }
private let pBurgundy = Color(hex: 0xFF5A0F1C)
private let pInk = Color(hex: 0xFF1C1C1E)
private let pMuted = Color(hex: 0xFF6D6D72)
private let pLine = Color(hex: 0xFFE5E5EA)
private let pTint = Color(hex: 0xFFF7F2EE)
private let pGold = Color(hex: 0xFFB08A45)

// MARK: - Invoice (A5, Arabic / English)

@MainActor
enum InvoicePDF {
    static let size = CGSize(width: 419.53, height: 595.28) // A5

    static func make(_ o: Order, customer: Customer?, settings: BusinessSettings) throws -> URL {
        let items = o.activeItems
        // first page holds fewer pieces (header + totals); the rest continue
        var chunks: [[(Int, OrderItem)]] = []
        let indexed = Array(items.enumerated())
        let first = 9, next = 16
        if indexed.count <= first { chunks = [indexed] } else {
            chunks.append(Array(indexed.prefix(first)))
            var rest = Array(indexed.dropFirst(first))
            while !rest.isEmpty { chunks.append(Array(rest.prefix(next))); rest = Array(rest.dropFirst(next)) }
        }
        let pages = chunks.enumerated().map { k, chunk in
            AnyView(InvoicePage(o: o, c: customer, biz: settings, rows: chunk, first: k == 0, last: k == chunks.count - 1, page: k + 1, pages: chunks.count))
        }
        return try PDFMaker.render(pages: pages, size: size, name: "\(o.invoiceNo).pdf")
    }
}

private struct InvoicePage: View {
    let o: Order
    let c: Customer?
    let biz: BusinessSettings
    let rows: [(Int, OrderItem)]
    let first: Bool, last: Bool
    let page: Int, pages: Int

    private func two(_ ar: String, _ en: String, strong: Bool = false, color: Color = pInk, size: CGFloat = 9.5) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(ar).font(pf(size, strong ? .bold : .medium)).foregroundStyle(color)
            Text(en).font(pf(6.5)).tracking(0.6).foregroundStyle(color == .white ? .white.opacity(0.8) : pMuted)
        }
    }
    private func amount(_ ar: String, _ en: String, _ v: Double, strong: Bool = false) -> some View {
        HStack {
            two(ar, en, strong: strong)
            Spacer()
            Text(Fmt.omrLatin(v)).font(pf(strong ? 11 : 9.5, strong ? .bold : .medium)).environment(\.layoutDirection, .leftToRight)
        }.padding(.vertical, 2.5)
    }

    var body: some View {
        let company = biz.companyName ?? "GH Shopper"
        let contact = [biz.phone, biz.instagram].compactMap { $0 }.joined(separator: "  ·  ")
        VStack(alignment: .leading, spacing: 0) {
            if first {
                HStack(alignment: .top, spacing: 10) {
                    Image("InvoiceLogo").resizable().scaledToFit().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(company).font(pf(12, .bold))
                        if let en = biz.companyNameEn { Text(en).font(pf(8)).foregroundStyle(pMuted) }
                        if let cr = biz.crNumber { Text("السجل التجاري  CR No. \(cr)").font(pf(7.5)).foregroundStyle(pMuted) }
                        if !contact.isEmpty { Text(contact).font(pf(7.5)).foregroundStyle(pMuted) }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("فاتورة").font(pf(18, .bold)).foregroundStyle(pBurgundy)
                        Text("INVOICE").font(pf(7)).tracking(2.5).foregroundStyle(pMuted)
                    }
                }
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        two("العميل", "Bill to", size: 8)
                        Text(c?.name ?? "—").font(pf(10.5, .bold))
                        if let p = c?.phone { Text(p).font(pf(8.5)).foregroundStyle(pMuted) }
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        two("رقم الفاتورة", "Invoice no.", size: 8)
                        Text(o.invoiceNo).font(pf(10, .bold))
                        two("التاريخ", "Date", size: 8).padding(.top, 3)
                        Text(Fmt.date(o.createdAt)).font(pf(9.5, .medium))
                    }
                }
                .padding(10)
                .background(pTint, in: RoundedRectangle(cornerRadius: 6))
                .padding(.top, 16)
            }
            // items
            HStack {
                Text("#").font(pf(8)).foregroundStyle(pMuted).frame(width: 16, alignment: .leading)
                two("القطعة", "Item", strong: true, size: 8.5)
                Spacer()
                two("السعر", "Price (OMR)", strong: true, size: 8.5)
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
            .overlay(alignment: .bottom) { Rectangle().fill(pBurgundy).frame(height: 0.9) }
            .padding(.top, first ? 16 : 0)
            ForEach(rows, id: \.1.id) { k, it in
                HStack(alignment: .top) {
                    Text("\(k + 1)").font(pf(8.5)).foregroundStyle(pMuted).frame(width: 16, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        if let b = it.brand { Text(b.uppercased()).font(pf(7)).tracking(1).foregroundStyle(pGold) }
                        Text(it.name).font(pf(10, .medium))
                        if let d = it.details { Text(d).font(pf(8)).foregroundStyle(pMuted) }
                    }
                    Spacer(minLength: 10)
                    Text(Fmt.plainOmr(it.price)).font(pf(10, .medium))
                }
                .padding(.horizontal, 6).padding(.vertical, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(pLine).frame(height: 0.6) }
            }
            if last {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        if !o.payments.isEmpty {
                            two("الدفعات", "Payments", strong: true, size: 8.5).padding(.bottom, 2)
                            ForEach(o.payments) { p in
                                Text("\(Fmt.date(p.paidOn))  ·  \(Fmt.omrLatin(p.amount))\(p.method.map { "  ·  \($0)" } ?? "")").font(pf(7.5)).foregroundStyle(pMuted)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 0) {
                        amount("مجموع القطع", "Subtotal", o.itemsTotal)
                        if o.deliveryFee > 0 { amount("التوصيل", "Delivery", o.deliveryFee) }
                        if o.tax > 0 { amount("الضريبة", "Tax", o.tax) }
                        if o.discount > 0 { amount(o.discountLabel ?? "خصم", "Discount", -o.discount) }
                        Rectangle().fill(pLine).frame(height: 0.6).padding(.vertical, 4)
                        amount("الإجمالي", "Total", o.total, strong: true)
                        if o.paid > 0 { amount("المدفوع", "Paid", o.paid) }
                        HStack {
                            two("المتبقي", "Balance due", strong: true, color: .white)
                            Spacer()
                            Text(Fmt.omrLatin(max(0, o.remaining))).font(pf(12, .bold)).foregroundStyle(.white).environment(\.layoutDirection, .leftToRight)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(pBurgundy, in: RoundedRectangle(cornerRadius: 6))
                        .padding(.top, 6)
                    }
                    .frame(width: 170)
                }
                .padding(.top, 12)
                if let bank = biz.bankDetails {
                    two("بيانات التحويل", "Bank details", strong: true, size: 8.5).padding(.top, 14)
                    Text(bank).font(pf(8.5)).padding(.top, 2)
                }
                if let note = biz.invoiceNote { Text(note).font(pf(8)).foregroundStyle(pMuted).padding(.top, 10) }
                VStack(spacing: 0) {
                    Text("شكراً لثقتكم").font(pf(12, .bold)).foregroundStyle(pBurgundy)
                    Text("Thank you for your trust").font(pf(7)).tracking(1).foregroundStyle(pMuted)
                }
                .frame(maxWidth: .infinity).padding(.top, 16)
            }
            Spacer(minLength: 0)
            HStack {
                Text(([company] + [biz.crNumber.map { "س.ت \($0)" }, biz.taxNumber.map { "الرقم الضريبي \($0)" }, biz.address].compactMap { $0 }).joined(separator: "  ·  "))
                    .font(pf(7)).foregroundStyle(pMuted).lineLimit(1)
                Spacer()
                Text("\(page)/\(pages)").font(pf(7)).foregroundStyle(pMuted)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(pLine).frame(height: 0.6) }
        }
        .foregroundStyle(pInk)
        .padding(EdgeInsets(top: 30, leading: 30, bottom: 26, trailing: 30))
        .background(Color.white)
    }
}

// MARK: - Waybill (100 × 150 mm label)

@MainActor
enum WaybillPDF {
    static let size = CGSize(width: 283.46, height: 425.2)

    static func make(_ o: Order, customer: Customer?, settings: BusinessSettings, driverName: String?) throws -> URL {
        try PDFMaker.render(pages: [AnyView(WaybillPage(o: o, c: customer, biz: settings, driverName: driverName))], size: size, name: "Waybill-\(o.waybillNo).pdf")
    }

    /// Opens the print sheet (AirPrint label printer, or save as PDF).
    static func print(_ o: Order, customer: Customer?, settings: BusinessSettings, driverName: String?) async throws {
        let url = try make(o, customer: customer, settings: settings, driverName: driverName)
        let pc = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .grayscale
        info.jobName = "Waybill \(o.waybillNo)"
        pc.printInfo = info
        pc.printingItem = url
        await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
            pc.present(animated: true) { _, _, _ in k.resume() }
        }
    }
}

private struct WaybillPage: View {
    let o: Order
    let c: Customer?
    let biz: BusinessSettings
    let driverName: String?

    private func kicker(_ ar: String, _ en: String) -> some View {
        HStack(spacing: 4) {
            Text(ar).font(pf(6.8, .medium)).foregroundStyle(Color(hex: 0xFF555555))
            Text(en).font(pf(5.6)).tracking(1.4).foregroundStyle(Color(hex: 0xFF555555))
        }
    }
    private func rule(_ t: CGFloat = 0.6) -> some View { Rectangle().fill(.black).frame(height: t).padding(.vertical, 5) }

    private static func samePhone(_ a: String, _ b: String?) -> Bool {
        func last8(_ v: String) -> String { let d = v.filter(\.isNumber); return d.count >= 8 ? String(d.suffix(8)) : "" }
        let x = last8(a)
        return b != nil && !x.isEmpty && a.filter { !$0.isNumber && $0 != " " && $0 != "+" }.isEmpty && x == last8(b!)
    }

    private func phoneText(_ p: String) -> String {
        let d = p.filter(\.isNumber)
        let local = d.count == 11 && d.hasPrefix("968") ? String(d.dropFirst(3)) : d
        return local.count == 8 ? "+968 \(local.prefix(4)) \(local.suffix(4))" : p
    }

    var body: some View {
        let track = o.trackingToken.map { AppConfig.trackingBaseUrl + $0 } ?? "https://ghshopper.com"
        let collect = o.toCollect > 0
        var office: String? = nil
        var address: String? = o.deliveryAddress ?? c?.address
        // a Genacom office pickup is written first in the address by the server
        if let a = address, let m = a.firstMatch(of: #/^استلام من مكتب جيناكم: ([^،]+?)(?: \(([^)]*)\))?(?:،|$)/#) {
            office = String(m.output.1)
            let rest = a[m.range.upperBound...].trimmingCharacters(in: .whitespaces)
            address = rest.isEmpty ? nil : rest
        }
        if let a = address {
            let drop = Set([c?.name, c?.phone].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            let parts = a.replacing(#/https?:\/\/\S+/#, with: "").split(whereSeparator: { "،,·".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !drop.contains($0) && !Self.samePhone($0, c?.phone) }
            address = parts.isEmpty ? nil : parts.joined(separator: "، ")
        }
        let m = o.deliveryMethod
        let route: (String, String) = {
            switch m {
            case .genacomOffice, .noolOffice: return ("استلام من مكتب \(m!.carrier.label)\(office.map { " · \($0)" } ?? "")", "OFFICE PICKUP")
            case .gccGenacom, .gccDhl: return ("شحن خليجي · \(m!.carrier.label) · لباب البيت", "GCC · COURIER · DOOR")
            case .genacom, .nool: return ("\(m!.carrier.label) · لباب البيت", "COURIER · DOOR")
            default: return ("مندوب GH · لباب البيت", "GH DRIVER · DOOR")
            }
        }()
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("بوليصة شحن").font(pf(11, .bold))
                    Text("SHIPPING LABEL").font(pf(5.8)).tracking(1.6).foregroundStyle(Color(hex: 0xFF555555))
                }
                Spacer()
                Image("InvoiceLogo").resizable().scaledToFit().frame(height: 30)
            }
            rule(1.2)
            HStack {
                Text(route.0).font(pf(12.5, .bold)).foregroundStyle(.white).lineLimit(2)
                Spacer(minLength: 6)
                Text(route.1).font(pf(6)).tracking(1.2).foregroundStyle(.white)
            }
            .padding(.horizontal, 8).padding(.vertical, 6).background(.black)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    kicker("المستلم", "SHIP TO")
                    Text(c?.name ?? "—").font(pf(15, .bold)).lineLimit(2)
                    if let p = c?.phone { Text(phoneText(p)).font(pf(14, .medium)).environment(\.layoutDirection, .leftToRight) }
                    if let office { Text("يستلم من مكتب جيناكم \(office)").font(pf(9, .bold)).lineLimit(2) }
                    else if let city = c?.city { Text(city).font(pf(10, .bold)) }
                    if let address { Text(address).font(pf(8.2)).lineLimit(4) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 3) {
                    if let q = Codes.qr(track) { Image(uiImage: q).interpolation(.none).resizable().frame(width: 74, height: 74) }
                    Text("امسح للتتبّع").font(pf(6)).foregroundStyle(Color(hex: 0xFF555555))
                }
            }
            .padding(.top, 7)
            rule()
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(collect ? "حصّل عند التسليم" : "مدفوع · لا تحصّل شيء").font(pf(10.5, .bold)).foregroundStyle(collect ? .white : .black)
                    Text(collect ? "CASH ON DELIVERY" : "PREPAID").font(pf(5.8)).tracking(1.4).foregroundStyle(collect ? .white : Color(hex: 0xFF555555))
                }
                Spacer()
                if collect { Text(Fmt.omrLatin(o.toCollect)).font(pf(16, .bold)).foregroundStyle(.white).environment(\.layoutDirection, .leftToRight) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(collect ? Color.black : Color.white)
            .overlay(Rectangle().stroke(.black, lineWidth: 1))
            HStack {
                fact("الفاتورة", "INVOICE", o.invoiceNo)
                fact("القطع", "PIECES", "\(o.activeItems.count)")
                fact("التاريخ", "DATE", Fmt.date(o.createdAt))
            }
            .padding(.top, 7)
            if let t = o.carrierTracking, !o.carrierIsLink {
                HStack { kicker("رقم الشحنة", "SHIPMENT"); Spacer(); Text(t).font(pf(9.5, .bold)) }.padding(.top, 5)
            }
            if let d = driverName { Text("المندوب: \(d)").font(pf(8, .medium)).padding(.top, 5) }
            if let n = o.driverNote { Text("ملاحظة: \(n)").font(pf(8, .medium)).lineLimit(2) }
            Spacer(minLength: 0)
            if let b = Codes.code128(o.waybillNo) { Image(uiImage: b).interpolation(.none).resizable().frame(height: 36) }
            Text(o.waybillNo).font(pf(13, .bold)).tracking(2).frame(maxWidth: .infinity).padding(.top, 2)
            rule(1.2)
            HStack(spacing: 6) {
                kicker("المرسل", "FROM")
                Text(([biz.companyName ?? "GH Shopper"] + [biz.phone, biz.instagram].compactMap { $0 }).joined(separator: "  ·  ")).font(pf(7.5, .medium)).lineLimit(1)
            }
        }
        .foregroundStyle(.black)
        .padding(12.75)
        .background(Color.white)
    }

    private func fact(_ ar: String, _ en: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            kicker(ar, en)
            Text(v).font(pf(9, .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
