import Foundation
import Security

/// A failed request, with a message that can be shown to the user.
struct ApiError: LocalizedError {
    let message: String
    var status: Int? = nil
    var errorDescription: String? { message }
}

/// The signed-in account: the owner (admin) or a delivery driver.
struct Session: Equatable {
    let token: String
    let role: String
    let name: String
    var isDriver: Bool { role == "driver" }
}

enum AppConfig {
    static let apiBaseUrl = "https://ghshopper.com/api"
    static let trackingBaseUrl = "https://ghshopper.com/track/?t="
}

/// Talks to the GH Shopper server (Laravel on ghshopper.com).
/// The login token is kept in the keychain.
@MainActor
final class Api: ObservableObject {
    static let shared = Api()

    @Published private(set) var session: Session?
    @Published private(set) var restored = false

    var cacheKey: String { "\(session?.role ?? ""):\(session?.name ?? "")" }

    private init() {}

    // MARK: session

    func restore() {
        if let token = Keychain.get("gh_api_token"), let role = Keychain.get("gh_api_role") {
            session = Session(token: token, role: role, name: Keychain.get("gh_api_name") ?? "")
        }
        restored = true
    }

    /// Drivers type their phone; it maps to their private sign-in e-mail.
    static func loginEmail(_ input: String) -> String {
        let t = input.trimmingCharacters(in: .whitespaces)
        if t.contains("@") { return t }
        var d = Fmt.normalizeDigits(t).filter(\.isNumber)
        if d.count == 8 { d = "968" + d }
        return "d\(d)@drivers.ghshopper.com"
    }

    func login(_ emailOrPhone: String, password: String) async throws {
        let res = try await send("POST", "/auth/login", body: [
            "email": Api.loginEmail(emailOrPhone), "password": password, "device": "gh-iphone",
        ], token: nil)
        guard let token = J(res)["token"].string else { throw ApiError(message: "ما قدرنا نسجّل دخول") }
        let me = J(try await send("GET", "/ps/me", token: token))
        let role = me["role"].string ?? "none"
        if role != "admin" && role != "driver" {
            _ = try? await send("POST", "/auth/logout", token: token)
            throw ApiError(message: "هذا الحساب ما له صلاحية على التطبيق")
        }
        let s = Session(token: token, role: role, name: me["name"].string ?? "")
        Keychain.set("gh_api_token", token)
        Keychain.set("gh_api_role", role)
        Keychain.set("gh_api_name", s.name)
        session = s
    }

    func logout() {
        let token = session?.token
        session = nil
        ["gh_api_token", "gh_api_role", "gh_api_name"].forEach(Keychain.delete)
        if let token { Task { _ = try? await send("POST", "/auth/logout", token: token) } }
    }

    // MARK: requests

    @discardableResult func get(_ path: String) async throws -> Any? { try await send("GET", path) }
    @discardableResult func post(_ path: String, _ body: [String: Any?] = [:]) async throws -> Any? { try await send("POST", path, body: body) }
    @discardableResult func put(_ path: String, _ body: [String: Any?] = [:]) async throws -> Any? { try await send("PUT", path, body: body) }
    @discardableResult func patch(_ path: String, _ body: [String: Any?] = [:]) async throws -> Any? { try await send("PATCH", path, body: body) }
    @discardableResult func delete(_ path: String, _ body: [String: Any?]? = nil) async throws -> Any? { try await send("DELETE", path, body: body) }

    /// Sends a photo with optional form fields.
    @discardableResult
    func upload(_ path: String, field: String, data: Data, fields: [String: String] = [:]) async throws -> Any? {
        var req = URLRequest(url: URL(string: AppConfig.apiBaseUrl + path)!)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        let boundary = "gh-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        headers(session?.token).forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        var body = Data()
        for (k, v) in fields {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
        return try await perform(req)
    }

    private func headers(_ token: String?) -> [String: String] {
        var h = ["Accept": "application/json"]
        if let token { h["Authorization"] = "Bearer \(token)" }
        return h
    }

    private func send(_ method: String, _ path: String, body: [String: Any?]? = nil, token: String?? = .none) async throws -> Any? {
        var req = URLRequest(url: URL(string: AppConfig.apiBaseUrl + path)!)
        req.httpMethod = method
        req.timeoutInterval = 30
        let t: String? = { if case .some(let v) = token { return v }; return session?.token }()
        headers(t).forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body.mapValues { $0 ?? NSNull() })
        }
        return try await perform(req)
    }

    private func perform(_ req: URLRequest) async throws -> Any? {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw ApiError(message: "ما في اتصال بالإنترنت أو السيرفر ما رد")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if (200..<300).contains(status) { return json }

        let expired = status == 401 && session != nil
        if expired { logout() }
        var msg: String? = nil
        let j = J(json)
        msg = j["message"].string
        if let errors = j["errors"].dict, let first = errors.values.first {
            msg = J(first)[0].string ?? msg
        }
        if expired { msg = "انتهت الجلسة، سجّل دخول مرة ثانية" }
        if status == 403 && msg == nil { msg = "ما عندك صلاحية" }
        if status >= 500 { msg = "صار خطأ في السيرفر، حاول بعد شوي" }
        throw ApiError(message: msg ?? "صار خطأ (\(status))", status: status)
    }
}

/// Small keychain wrapper for the login token.
enum Keychain {
    static func set(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}
