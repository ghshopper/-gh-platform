import Foundation

/// Gulf phone numbers. Oman is stored as 8 local digits (like the website);
/// every other country is stored with its code: "+965 1234 5678".
struct GulfCountry: Hashable, Identifiable {
    let code: String      // "968"
    let name: String      // "عُمان"
    let short: String     // "OM"
    let length: Int       // local digits, without the leading 0
    let starts: [Character]

    var id: String { code }

    static let oman    = GulfCountry(code: "968", name: "عُمان",    short: "OM", length: 8, starts: ["7", "9", "2"])
    static let saudi   = GulfCountry(code: "966", name: "السعودية", short: "SA", length: 9, starts: ["5", "1"])
    static let uae     = GulfCountry(code: "971", name: "الإمارات", short: "AE", length: 9, starts: ["5", "2", "3", "4", "6", "7", "9"])
    static let kuwait  = GulfCountry(code: "965", name: "الكويت",   short: "KW", length: 8, starts: ["5", "6", "9", "2"])
    static let qatar   = GulfCountry(code: "974", name: "قطر",      short: "QA", length: 8, starts: ["3", "5", "6", "7", "4"])
    static let bahrain = GulfCountry(code: "973", name: "البحرين",  short: "BH", length: 8, starts: ["3", "6", "1"])

    static let all: [GulfCountry] = [.oman, .saudi, .uae, .kuwait, .qatar, .bahrain]

    /// Digits typed for this country, without the code and the leading 0.
    func clean(_ local: String) -> String {
        var d = normalizeDigits(local).filter { $0.isNumber && $0.isASCII }
        while d.hasPrefix("0") { d.removeFirst() }
        return d
    }

    func isValid(_ local: String) -> Bool {
        let d = clean(local)
        guard d.count == length, let f = d.first else { return false }
        return starts.contains(f)
    }

    /// The value sent to the server.
    func compose(_ local: String) -> String {
        let d = clean(local)
        if d.isEmpty { return "" }
        if self == .oman { return d }
        return "+\(code) \(GulfCountry.group(d))"
    }

    static func group(_ d: String) -> String {
        if d.count == 8 { return "\(d.prefix(4)) \(d.suffix(4))" }
        if d.count == 9 { return "\(d.prefix(2)) \(d.dropFirst(2).prefix(3)) \(d.suffix(4))" }
        return d
    }

    /// Splits a stored or pasted number into its country and local digits.
    static func split(_ phone: String?) -> (GulfCountry, String) {
        var d = normalizeDigits(phone ?? "").filter { $0.isNumber && $0.isASCII }
        if d.hasPrefix("00") { d.removeFirst(2) }
        for c in all where d.hasPrefix(c.code) {
            let rest = String(d.dropFirst(c.code.count))
            let local = rest.hasPrefix("0") ? String(rest.dropFirst()) : rest
            if local.count == c.length { return (c, local) }
        }
        return (.oman, d)
    }
}

/// "+965 1234 5678" for any stored Gulf number; Omani numbers stay local ("9555 1234").
func prettyPhone(_ phone: String?) -> String? {
    guard let phone, !phone.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    let (c, local) = GulfCountry.split(phone)
    if c == .oman {
        return local.count == 8 ? GulfCountry.group(local) : phone
    }
    return "+\(c.code) \(GulfCountry.group(local))"
}
