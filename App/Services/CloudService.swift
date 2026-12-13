import Foundation
import Observation

/// Firebase bağlantısı (web sürümüyle aynı proje ve aynı Firestore belgesi).
/// Firebase iOS SDK'sı Firebase konsolunda kayıtlı bir iOS uygulaması ister; bunun yerine
/// Firebase'in resmî REST uç noktaları web API anahtarıyla kullanılır:
///  • Kimlik: identitytoolkit.googleapis.com ve securetoken.googleapis.com
///  • Veri:   firestore.googleapis.com  →  users/{uid}  ve  users/{uid}/private/settings
/// Güvenliği firestore.rules sağlar (her kullanıcı yalnızca kendi belgesine erişir).
enum FirebaseConfig {
    static let apiKey = "AIzaSyB2IsqmpkU0ZtAgk0hT45CxxDOI5TCjMOM"
    static let projectId = "linguapath-4dbbd"
    static var isConfigured: Bool { !apiKey.isEmpty && !projectId.isEmpty }
}

struct CloudUser: Codable, Equatable {
    var uid: String
    var email: String?
    var displayName: String?
    var isAnonymous: Bool
    var providers: [String]
    var idToken: String
    var refreshToken: String
    var expiresAt: Date

    var providerLabel: String {
        if isAnonymous { return T("Misafir", "Guest") }
        if providers.contains("apple.com") { return "Apple" }
        if providers.contains("google.com") { return "Google" }
        return T("E-posta", "Email")
    }
}

struct CloudError: LocalizedError {
    let code: String
    var errorDescription: String? { Self.message(code) }

    static func message(_ code: String) -> String {
        switch code.components(separatedBy: " ").first ?? code {
        case "INVALID_EMAIL", "MISSING_EMAIL": return T("E-posta adresi geçersiz.", "That email address is invalid.")
        case "MISSING_PASSWORD": return T("Şifreni yaz.", "Enter your password.")
        case "WEAK_PASSWORD": return T("Şifre en az 6 karakter olmalı.", "Password must be at least 6 characters.")
        case "EMAIL_EXISTS": return T("Bu e-posta ile zaten bir hesap var. Giriş yapmayı dene.", "An account already exists with this email. Try signing in.")
        case "INVALID_LOGIN_CREDENTIALS", "INVALID_PASSWORD", "EMAIL_NOT_FOUND": return T("E-posta veya şifre hatalı.", "Incorrect email or password.")
        case "USER_DISABLED": return T("Bu hesap devre dışı.", "This account is disabled.")
        case "TOO_MANY_ATTEMPTS_TRY_LATER": return T("Çok fazla deneme yapıldı. Biraz bekleyip tekrar dene.", "Too many attempts. Wait a bit and try again.")
        case "OPERATION_NOT_ALLOWED", "ADMIN_ONLY_OPERATION": return T("Bu giriş yöntemi Firebase'de etkin değil.", "This sign-in method is not enabled in Firebase.")
        case "CREDENTIAL_TOO_OLD_LOGIN_AGAIN", "TOKEN_EXPIRED", "USER_NOT_FOUND", "INVALID_ID_TOKEN": return T("Güvenlik için çıkış yapıp tekrar giriş yap.", "For security, sign out and sign in again.")
        case "network": return T("İnternet bağlantısı yok gibi görünüyor.", "Looks like you are offline.")
        case "not-signed-in": return T("Önce giriş yap.", "Sign in first.")
        default: return T("Bir şeyler ters gitti. Tekrar dene.", "Something went wrong. Please try again.")
        }
    }
}

@MainActor
@Observable
final class CloudService {
    static let shared = CloudService()

    private(set) var user: CloudUser? { didSet { persistSession() } }
    var syncing = false
    var lastSync: Date?
    var lastError: String?

    /// Bu cihazın kimliği: kendi yazdığımız değişikliği yeniden uygulamamak için.
    let deviceId: String = {
        if let v = UserDefaults.standard.string(forKey: "lp-device") { return v }
        let v = "ios-" + UUID().uuidString.prefix(8).lowercased()
        UserDefaults.standard.set(v, forKey: "lp-device")
        return v
    }()

    private let sessionAccount = "firebase-session"
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    private init() {
        if let raw = KeychainHelper.load(account: sessionAccount), let data = raw.data(using: .utf8) {
            user = try? JSONDecoder().decode(CloudUser.self, from: data)
        }
    }

    private func persistSession() {
        if let user, let data = try? JSONEncoder().encode(user), let raw = String(data: data, encoding: .utf8) {
            KeychainHelper.save(raw, account: sessionAccount)
        } else {
            KeychainHelper.save("", account: sessionAccount)
        }
    }

    // MARK: - Kimlik doğrulama

    func signInAnonymously() async throws {
        let r = try await identity("accounts:signUp", ["returnSecureToken": true])
        try await adopt(r, anonymous: true)
    }

    /// Misafir hesabı varsa e-postayı ona bağlar (uid ve veriler korunur), yoksa yeni hesap açar.
    func signUp(email: String, password: String, name: String) async throws {
        var body: [String: Any] = ["email": email, "password": password, "returnSecureToken": true]
        // accounts:signUp + idToken: e-posta/şifreyi mevcut misafir hesabına bağlar (web SDK'sının linkWithCredential'ı da böyle çalışır)
        if let current = user, current.isAnonymous { body["idToken"] = try await validToken() }
        let r = try await identity("accounts:signUp", body)
        try await adopt(r, anonymous: false)
        if !name.isEmpty { _ = try? await identity("accounts:update", ["idToken": try await validToken(), "displayName": name, "returnSecureToken": false]); user?.displayName = name }
    }

    func signIn(email: String, password: String) async throws {
        let r = try await identity("accounts:signInWithPassword", ["email": email, "password": password, "returnSecureToken": true])
        try await adopt(r, anonymous: false)
    }

    func sendPasswordReset(email: String) async throws {
        _ = try await identity("accounts:sendOobCode", ["requestType": "PASSWORD_RESET", "email": email])
    }

    /// Apple ile giriş: cihazdaki Apple kimlik jetonu Firebase'e verilir. Misafir hesabı varsa ona bağlanır.
    func signInWithApple(identityToken: String, rawNonce: String, fullName: String?) async throws {
        var body: [String: Any] = [
            "postBody": "id_token=\(identityToken)&providerId=apple.com&nonce=\(rawNonce)",
            "requestUri": "http://localhost",
            "returnSecureToken": true,
            "returnIdpCredential": true
        ]
        if let current = user, current.isAnonymous { body["idToken"] = try await validToken() }
        var r: [String: Any]
        do {
            r = try await identity("accounts:signInWithIdp", body)
        } catch let e as CloudError where e.code.hasPrefix("FEDERATED_USER_ID_ALREADY_LINKED") {
            // Bu Apple kimliği başka bir hesapta: misafiri bırakıp o hesaba gir.
            body.removeValue(forKey: "idToken")
            r = try await identity("accounts:signInWithIdp", body)
        }
        try await adopt(r, anonymous: false)
        if let fullName, !fullName.isEmpty, user?.displayName == nil {
            _ = try? await identity("accounts:update", ["idToken": try await validToken(), "displayName": fullName, "returnSecureToken": false])
            user?.displayName = fullName
        }
    }

    func signOut() {
        user = nil
        lastSync = nil
        lastError = nil
    }

    /// Hesabı ve buluttaki tüm verileri siler.
    func deleteAccount() async throws {
        guard let uid = user?.uid else { throw CloudError(code: "not-signed-in") }
        let token = try await validToken()
        // Oturum kayıtları (web'in yazdığı geçmiş)
        if let list = try? await firestore("GET", "users/\(uid)/sessions?pageSize=300", token: token),
           let docs = list["documents"] as? [[String: Any]] {
            for d in docs { if let name = d["name"] as? String, let path = name.components(separatedBy: "/documents/").last { _ = try? await firestore("DELETE", path, token: token) } }
        }
        _ = try? await firestore("DELETE", "users/\(uid)/private/settings", token: token)
        _ = try await firestore("DELETE", "users/\(uid)", token: token)
        _ = try await identity("accounts:delete", ["idToken": token])
        signOut()
    }

    private func adopt(_ r: [String: Any], anonymous: Bool) async throws {
        guard let uid = r["localId"] as? String, let idToken = r["idToken"] as? String,
              let refresh = r["refreshToken"] as? String else { throw CloudError(code: "unknown") }
        let expires = Double(r["expiresIn"] as? String ?? "3600") ?? 3600
        var u = CloudUser(uid: uid, email: r["email"] as? String, displayName: r["displayName"] as? String,
                          isAnonymous: anonymous, providers: [], idToken: idToken, refreshToken: refresh,
                          expiresAt: Date().addingTimeInterval(expires - 60))
        // Bağlı sağlayıcıları ve adı oku
        if let info = try? await identity("accounts:lookup", ["idToken": idToken]),
           let first = (info["users"] as? [[String: Any]])?.first {
            u.email = first["email"] as? String ?? u.email
            u.displayName = first["displayName"] as? String ?? u.displayName
            u.providers = (first["providerUserInfo"] as? [[String: Any]])?.compactMap { $0["providerId"] as? String } ?? []
            u.isAnonymous = u.providers.isEmpty && u.email == nil
        }
        user = u
    }

    /// Geçerli kimlik jetonu; süresi dolmuşsa yeniler.
    func validToken() async throws -> String {
        guard var u = user else { throw CloudError(code: "not-signed-in") }
        if u.expiresAt > Date() { return u.idToken }
        var req = URLRequest(url: URL(string: "https://securetoken.googleapis.com/v1/token?key=\(FirebaseConfig.apiKey)")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "grant_type=refresh_token&refresh_token=\(u.refreshToken)".data(using: .utf8)
        let r = try await send(req)
        guard let token = r["id_token"] as? String else { throw CloudError(code: "TOKEN_EXPIRED") }
        u.idToken = token
        u.refreshToken = r["refresh_token"] as? String ?? u.refreshToken
        u.expiresAt = Date().addingTimeInterval((Double(r["expires_in"] as? String ?? "3600") ?? 3600) - 60)
        user = u
        return token
    }

    // MARK: - Firestore

    /// users/{uid} belgesi (yoksa nil).
    func loadUserDoc() async throws -> [String: Any]? {
        guard let uid = user?.uid else { return nil }
        do {
            let doc = try await firestore("GET", "users/\(uid)", token: try await validToken())
            return FirestoreValue.decodeFields(doc["fields"] as? [String: Any] ?? [:])
        } catch let e as CloudError where e.code == "NOT_FOUND" {
            return nil
        }
    }

    func saveUserDoc(_ data: [String: Any]) async throws {
        guard let uid = user?.uid else { return }
        var fields = data
        fields["device"] = deviceId
        fields["schema"] = 1
        fields["updatedAt"] = FirestoreValue.Timestamp(date: Date())
        _ = try await firestore("PATCH", "users/\(uid)", token: try await validToken(),
                                body: ["fields": FirestoreValue.encodeFields(fields)])
    }

    func loadSettings() async -> [String: Any]? {
        guard let uid = user?.uid, let token = try? await validToken(),
              let doc = try? await firestore("GET", "users/\(uid)/private/settings", token: token) else { return nil }
        return FirestoreValue.decodeFields(doc["fields"] as? [String: Any] ?? [:])
    }

    /// Yalnızca verilen sağlayıcının anahtarını günceller (web'deki merge ile aynı).
    func saveKey(_ key: String, provider: String) async {
        guard let uid = user?.uid, let token = try? await validToken() else { return }
        let path = "users/\(uid)/private/settings?updateMask.fieldPaths=keys.\(provider)&updateMask.fieldPaths=updatedAt"
        let fields: [String: Any] = ["keys": [provider: key], "updatedAt": FirestoreValue.Timestamp(date: Date())]
        _ = try? await firestore("PATCH", path, token: token, body: ["fields": FirestoreValue.encodeFields(fields)])
    }

    // MARK: - HTTP

    private func identity(_ method: String, _ body: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://identitytoolkit.googleapis.com/v1/\(method)?key=\(FirebaseConfig.apiKey)")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(req)
    }

    private func firestore(_ method: String, _ path: String, token: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        let base = "https://firestore.googleapis.com/v1/projects/\(FirebaseConfig.projectId)/databases/(default)/documents/"
        guard let url = URL(string: base + path) else { throw CloudError(code: "unknown") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try await send(req)
    }

    private func send(_ req: URLRequest) async throws -> [String: Any] {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch { throw CloudError(code: "network") }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let err = json["error"] as? [String: Any]
            let code = (err?["status"] as? String == "NOT_FOUND") ? "NOT_FOUND" : (err?["message"] as? String ?? "HTTP_\(http.statusCode)")
            throw CloudError(code: code)
        }
        return json
    }
}

// MARK: - Firestore değer dönüşümü (JSON ⇄ Firestore REST "Value")

enum FirestoreValue {
    struct Timestamp { let date: Date }

    static func encodeFields(_ dict: [String: Any]) -> [String: Any] {
        dict.mapValues { encode($0) }
    }

    static func encode(_ v: Any) -> [String: Any] {
        switch v {
        case is NSNull: return ["nullValue": NSNull()]
        case let t as Timestamp:
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return ["timestampValue": f.string(from: t.date)]
        case let s as String: return ["stringValue": s]
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return ["booleanValue": n.boolValue] }
            if CFNumberIsFloatType(n as CFNumber) {
                let d = n.doubleValue
                return d == d.rounded() && abs(d) < 9e15 ? ["integerValue": String(Int64(d))] : ["doubleValue": d]
            }
            return ["integerValue": n.stringValue]
        case let a as [Any]: return ["arrayValue": ["values": a.map { encode($0) }]]
        case let d as [String: Any]: return ["mapValue": ["fields": encodeFields(d)]]
        default: return ["nullValue": NSNull()]
        }
    }

    static func decodeFields(_ fields: [String: Any]) -> [String: Any] {
        fields.mapValues { decode($0) }
    }

    static func decode(_ any: Any) -> Any {
        guard let v = any as? [String: Any] else { return NSNull() }
        if let s = v["stringValue"] as? String { return s }
        if let b = v["booleanValue"] as? Bool { return b }
        if let i = v["integerValue"] as? String { return Int64(i) ?? 0 }
        if let d = v["doubleValue"] as? Double { return d }
        if let t = v["timestampValue"] as? String { return t }
        if let a = v["arrayValue"] as? [String: Any] { return (a["values"] as? [Any] ?? []).map { decode($0) } }
        if let m = v["mapValue"] as? [String: Any] { return decodeFields(m["fields"] as? [String: Any] ?? [:]) }
        return NSNull()
    }
}
