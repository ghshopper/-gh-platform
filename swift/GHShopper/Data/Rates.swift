import Foundation

/// Live exchange rates (OMR per one unit), refreshed at most every 6 hours
/// and cached on the device. Falls back to `defaultRates`.
@MainActor
final class Rates: ObservableObject {
    static let shared = Rates()
    @Published private(set) var rates: [String: Double] = [:]
    private(set) var updatedAt: Date?
    private let key = "gh_rates_v1"

    func rate(_ currency: String) -> Double { rates[currency] ?? defaultRates[currency] ?? 1 }
    var isLive: Bool { !rates.isEmpty }

    func rateText(_ currency: String) -> String {
        let r = rate(currency)
        return String(format: r >= 1 ? "%.3f" : "%.4f", r)
    }

    func load() async {
        if let d = UserDefaults.standard.dictionary(forKey: key) {
            rates = (d["rates"] as? [String: Double]) ?? [:]
            updatedAt = d["at"] as? Date
        }
        if let at = updatedAt, Date().timeIntervalSince(at) < 6 * 3600 { return }
        guard let url = URL(string: "https://open.er-api.com/v6/latest/OMR"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let perOmr = body["rates"] as? [String: Any] else { return }
        var out: [String: Double] = [:]
        for c in defaultRates.keys {
            if let v = (perOmr[c] as? NSNumber)?.doubleValue, v > 0 { out[c] = 1 / v }
        }
        guard !out.isEmpty else { return }
        rates = out
        updatedAt = Date()
        UserDefaults.standard.set(["rates": out, "at": updatedAt!], forKey: key)
        // the dashboard's estimates use the same live rates
        if let s = Api.shared.session, !s.isDriver {
            _ = try? await Api.shared.put("/ps/fx-rates", ["rates": out])
        }
    }
}

/// Trims trailing zeros: 12.50 → "12.5".
func numText(_ v: Double, digits: Int = 2) -> String {
    var s = String(format: "%.\(digits)f", v)
    if s.contains(".") {
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
    }
    return s
}
