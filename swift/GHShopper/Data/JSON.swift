import Foundation

/// Lenient reader for the server's JSON (numbers may come as strings, etc.).
struct J {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    subscript(_ key: String) -> J { J((raw as? [String: Any])?[key]) }
    subscript(_ i: Int) -> J {
        guard let a = raw as? [Any], i >= 0, i < a.count else { return J(nil) }
        return J(a[i])
    }

    var isNull: Bool { raw == nil }
    var dict: [String: Any]? { raw as? [String: Any] }
    var array: [J] { (raw as? [Any])?.map(J.init) ?? [] }

    /// Non-empty string, or nil.
    var string: String? {
        guard let raw else { return nil }
        let s: String
        if let v = raw as? String { s = v }
        else if let n = raw as? NSNumber { s = n.stringValue }
        else { s = "\(raw)" }
        return s.isEmpty ? nil : s
    }
    var str: String { string ?? "" }

    var double: Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }
    var num: Double { double ?? 0 }
    var int: Int? {
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) ?? Double(s).map { Int($0) } }
        return nil
    }
    var bool: Bool {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        return false
    }
    var date: Date? { string.flatMap(Fmt.parseDate) }
}
