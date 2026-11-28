import Foundation

enum Fmt {
    private static let omrF: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 3
        f.maximumFractionDigits = 3
        return f
    }()
    private static let curF: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()
    private static let dateF: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d/M/yyyy"
        return f
    }()
    private static let timeF: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d/M  h:mm a"
        return f
    }()
    private static let dayF: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let iso1: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso2 = ISO8601DateFormatter()

    static func plainOmr(_ v: Double) -> String { omrF.string(from: NSNumber(value: v)) ?? "0.000" }
    static func omr(_ v: Double) -> String { "\(plainOmr(v)) ر.ع" }
    static func omrLatin(_ v: Double) -> String { "\(plainOmr(v)) OMR" }
    static func money(_ v: Double, _ currency: String) -> String { "\(curF.string(from: NSNumber(value: v)) ?? "0") \(currency)" }
    static func date(_ d: Date?) -> String { d.map { dateF.string(from: $0) } ?? "—" }
    static func dateTime(_ d: Date) -> String { timeF.string(from: d) }
    static func day(_ d: Date) -> String { dayF.string(from: d) }

    static func parseDate(_ s: String) -> Date? {
        if let d = iso1.date(from: s) ?? iso2.date(from: s) { return d }
        if s.count == 10 { return dayF.date(from: s) }
        // "2026-11-27 10:00:00" or with microseconds
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ", "yyyy-MM-dd'T'HH:mm:ss"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    static func normalizeDigits(_ input: String) -> String {
        let arabic = Array("٠١٢٣٤٥٦٧٨٩"), persian = Array("۰۱۲۳۴۵۶۷۸۹")
        var out = ""
        for ch in input {
            if let a = arabic.firstIndex(of: ch) { out += String(a) }
            else if let p = persian.firstIndex(of: ch) { out += String(p) }
            else if ch == "٫" || ch == "," { out += "." }
            else if ch == "٬" { continue }
            else { out.append(ch) }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func parseAmount(_ input: String) -> Double? {
        let s = normalizeDigits(input)
        return s.isEmpty ? nil : Double(s)
    }

    /// Digits for wa.me links (Omani 8-digit numbers get 968).
    static func waPhone(_ phone: String?) -> String? {
        guard let phone else { return nil }
        var d = normalizeDigits(phone).filter(\.isNumber)
        if d.isEmpty { return nil }
        if d.hasPrefix("00") { d.removeFirst(2) }
        if d.count == 8 { d = "968" + d }
        return d
    }

    static func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
}

extension String {
    var nilIfEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
