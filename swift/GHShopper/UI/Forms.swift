import SwiftUI

/// A form screen in a sheet with Cancel / Save buttons.
struct FormSheet<Content: View>: View {
    let title: String
    var saveTitle = "حفظ"
    var saving = false
    var canSave = true
    let onSave: () async -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { content }
                .scrollContentBackground(.hidden)
                .background(GH.bg)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if saving { ProgressView() } else {
                            Button(saveTitle) { Task { await onSave() } }.bold().disabled(!canSave)
                        }
                    }
                }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .interactiveDismissDisabled(saving)
    }
}

/// Label + text field in a form row.
struct FieldRow: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var keyboard: UIKeyboardType = .default
    var body: some View {
        HStack {
            Text(label).foregroundStyle(GH.secondary).frame(width: 90, alignment: .leading)
            TextField(placeholder, text: $text).keyboardType(keyboard)
        }
    }
}

/// Amount field with a unit at the end; numbers stay left-to-right.
struct AmountRow: View {
    let label: String
    @Binding var text: String
    var suffix = "ر.ع"
    var body: some View {
        HStack {
            Text(label).foregroundStyle(GH.secondary)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: 160)
                .font(.ghMoney)
            Text(suffix).font(.ghSmall).foregroundStyle(GH.secondary)
        }
    }
}

/// Key / value line (totals, summaries).
struct KV: View {
    let key: String
    let value: String
    var strong = false
    var color: Color = GH.label
    init(_ key: String, _ value: String, strong: Bool = false, color: Color = GH.label) {
        self.key = key; self.value = value; self.strong = strong; self.color = color
    }
    var body: some View {
        HStack {
            Text(key).font(strong ? .ghHeadline : .ghBody).foregroundStyle(strong ? GH.label : GH.secondary)
            Spacer()
            Text(value).font(strong ? Font_.plex(17, .bold).monospacedDigit() : .ghMoney).foregroundStyle(color)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

/// Selling price typed in OMR, EUR or AED; foreign prices convert at today's
/// rate plus a commission, and the OMR result stays editable.
struct PriceDraft {
    static let currencies: [(String, String)] = [("OMR", "ر.ع"), ("EUR", "€ يورو"), ("AED", "درهم")]
    var currency = "OMR"
    var foreign = ""
    var commission = ""
    var omr = ""

    init(item: OrderItem? = nil) {
        if let item {
            currency = item.listCurrency ?? "OMR"
            if let l = item.listPrice { foreign = numText(l) }
            if let c = item.commissionPct { commission = numText(c) }
            if item.price > 0 { omr = numText(item.price, digits: 3) }
        } else {
            let last = UserDefaults.standard.double(forKey: "gh_last_commission")
            if last > 0 { commission = numText(last) }
        }
    }

    var isForeign: Bool { currency != "OMR" }
    @MainActor var rate: Double { Rates.shared.rate(currency) }
    var foreignAmount: Double { Fmt.parseAmount(foreign) ?? 0 }
    var commissionPct: Double { Fmt.parseAmount(commission) ?? 0 }
    @MainActor var computed: Double { foreignAmount * rate * (1 + commissionPct / 100) }
    var omrValue: Double { Fmt.parseAmount(omr) ?? 0 }

    @MainActor mutating func recompute() {
        guard isForeign else { return }
        omr = foreignAmount > 0 ? numText(computed, digits: 3) : ""
    }

    var fields: [String: Any?] {
        let has = isForeign && foreignAmount > 0
        return ["price": omrValue, "list_price": has ? foreignAmount : nil, "list_currency": has ? currency : nil, "commission_pct": has ? commissionPct : nil]
    }

    func remember() { if isForeign { UserDefaults.standard.set(commissionPct, forKey: "gh_last_commission") } }
}

struct PriceFields: View {
    @Binding var draft: PriceDraft
    var body: some View {
        let symbol = draft.currency == "EUR" ? "€" : (draft.currency == "AED" ? "د.إ" : "ر.ع")
        Picker("العملة", selection: $draft.currency) {
            ForEach(PriceDraft.currencies, id: \.0) { Text($0.1).tag($0.0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: draft.currency) { _, _ in draft.recompute() }
        if draft.isForeign {
            AmountRow(label: draft.currency == "EUR" ? "السعر باليورو" : "السعر بالدرهم", text: $draft.foreign, suffix: symbol)
                .onChange(of: draft.foreign) { _, _ in draft.recompute() }
            AmountRow(label: "العمولة", text: $draft.commission, suffix: "٪")
                .onChange(of: draft.commission) { _, _ in draft.recompute() }
        }
        AmountRow(label: draft.isForeign ? "السعر للعميل" : "السعر", text: $draft.omr)
        if draft.isForeign && draft.foreignAmount > 0 {
            Text("\(numText(draft.foreignAmount)) \(symbol) × \(Rates.shared.rateText(draft.currency))"
                 + (draft.commissionPct > 0 ? " + \(numText(draft.commissionPct))٪" : "") + " = \(Fmt.omr(draft.computed))")
                .font(.ghSmall).foregroundStyle(GH.secondary)
        }
    }
}

/// Payment methods offered when recording a payment.
let paymentMethods = ["تحويل بنكي", "نقداً", "رابط دفع", "أخرى"]
