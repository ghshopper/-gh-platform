import SwiftUI

/// What the assistant understood: a draft for the new-order form. Nothing is saved from it directly.
struct AssistantDraft {
    struct Person { let id: String; let name: String; let phone: String? }
    struct Piece {
        let brand: String?
        let name: String
        let details: String?
        let sellPrice: Double?
        let sellCurrency: String
        let planPlace: PurchasePlace?
        let planStore: String?
        let estCost: Double?
        let estCurrency: String?
    }

    let summary: String?
    let missing: [String]
    let customerName: String?
    let customerPhone: String?
    let match: Person?
    let candidates: [Person]
    let tripId: String?
    let items: [Piece]
    let deliveryMethod: DeliveryMethod?
    let deposit: Double?
    let depositMethod: String?
    let notes: String?

    init(_ m: JSON) {
        summary = js(m["summary"])
        missing = (m["missing"] as? [Any])?.compactMap { js($0) } ?? []
        let c = m["customer"] as? JSON ?? [:]
        customerName = js(c["name"])
        customerPhone = js(c["phone"])
        func person(_ v: Any?) -> Person? {
            guard let p = v as? JSON, let id = js(p["id"]) else { return nil }
            return Person(id: id, name: jstr(p["name"]), phone: js(p["phone"]))
        }
        match = person(c["match"])
        candidates = (c["candidates"] as? [Any])?.compactMap(person) ?? []
        tripId = js(m["trip_id"])
        items = (m["items"] as? [JSON] ?? []).map { i in
            Piece(brand: js(i["brand"]), name: jstr(i["name"]), details: js(i["details"]),
                  sellPrice: jdn(i["sell_price"]), sellCurrency: js(i["sell_currency"]) ?? "OMR",
                  planPlace: PurchasePlace.from(js(i["plan_place"])), planStore: js(i["plan_store"]),
                  estCost: jdn(i["est_cost"]), estCurrency: js(i["est_currency"]))
        }
        deliveryMethod = DeliveryMethod.from(js(m["delivery_method"]))
        deposit = jdn(m["deposit"])
        depositMethod = js(m["deposit_method"])
        notes = js(m["notes"])
    }
}

/// Type or say the order; the assistant fills the new-order form for review.
struct AssistantSheet: View {
    var onDraft: (AssistantDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var mic = Dictation()
    @State private var text = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    private let example = "طلب لسارة ٩٩١٢٣٤٥٦، محفظة ديور سعرها ٢٢٠ ريال، بنجيبها من رحلة ميلان ديسمبر من المطار بـ ٣٩٠ يورو، عربون ٥٠ تحويل"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("اكتب الطلب أو قوله بصوتك، وأنا أعبّي لك الفورم. تراجعه وتحفظه بنفسك.")
                        .font(.gh(14)).foregroundStyle(GH.secondary)

                    ZStack(alignment: .topLeading) {
                        if text.isEmpty && !mic.listening {
                            Text(example).font(.gh(16)).foregroundStyle(GH.tertiary)
                                .padding(.horizontal, 16).padding(.vertical, 14)
                                .allowsHitTesting(false)
                        }
                        TextField("", text: $text, axis: .vertical)
                            .font(.gh(16)).foregroundStyle(GH.label)
                            .lineLimit(5...14)
                            .focused($focused)
                            .padding(.horizontal, 16).padding(.vertical, 14)
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(GH.card))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(mic.listening ? GH.burgundy : GH.border, lineWidth: mic.listening ? 1.5 : 1))

                    micButton

                    PrimaryButton("جهّز الطلب", icon: "sparkles", busy: busy, action: runAction)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("يفهم:").font(.gh(13, .semibold)).foregroundStyle(GH.secondary)
                        Text("العميل ورقمه · البراند والقطعة والمقاس واللون · سعر البيع بالريال أو اليورو أو الدرهم · الرحلة · من وين بنشتريها (بوتيك، مطار، دبي) وكم بتكلفنا · التوصيل · العربون وطريقة الدفع · وأي ملاحظة.")
                            .font(.gh(13)).foregroundStyle(GH.tertiary)
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(GH.bg)
            .navigationTitle("المساعد")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { NavButton("إلغاء") { mic.stop(); dismiss() } }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: mic.text) { _, v in if mic.listening { text = v } }
        .onDisappear { mic.stop() }
    }

    private var micButton: some View {
        Button {
            if mic.listening { mic.stop() } else { focused = false; Task { await mic.start(after: text) } }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: mic.listening ? "stop.fill" : "mic.fill").font(.system(size: 17))
                Text(mic.listening ? "أسمعك… اضغط إذا خلصت" : "قول الطلب بصوتك").font(.gh(16, .semibold))
            }
            .foregroundStyle(mic.listening ? .white : GH.burgundy)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(mic.listening ? GH.burgundy : GH.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(GH.border, lineWidth: mic.listening ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    private var runAction: (() -> Void)? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 4 { return nil }
        return { run() }
    }

    private func run() {
        mic.stop()
        focused = false
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let res = try await Api.shared.post("/ps/assistant/draft", ["text": t]) as? JSON ?? [:]
                guard jb(res["ok"]) else {
                    toast(js(res["message"]) ?? "ما قدرت أفهم الطلب", error: true)
                    return
                }
                if js(res["intent"]) == "other" {
                    toast("هذا مب طلب، اكتب تفاصيل الطلب", error: true)
                    return
                }
                let d = AssistantDraft(res)
                dismiss()
                onDraft(d)
            } catch {
                toastError(error)
            }
        }
    }
}
