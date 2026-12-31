import Foundation
import Security

enum SocialError: LocalizedError {
    case http(Int, String), invalidResponse, secureStorage, noService
    var errorDescription: String? {
        switch self {
        case let .http(status, reason):
            if status == 401 { return "Sign-in was not accepted. Check your details or sign in again." }
            if status == 429 { return "Too many requests. Give it a moment and try again." }
            return reason.isEmpty ? "The server returned an error (\(status))." : String(reason.prefix(180))
        case .invalidResponse: return "The server returned an unexpected response."
        case .secureStorage: return "Veloq couldn't access this iPhone's secure sign-in storage."
        case .noService: return "Choose a Veloq server first."
        }
    }
}

private final class SocialNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct HostedAuthUser: Decodable { let id: String; let email: String? }
private struct HostedAuthResponse: Decodable {
    let accessToken: String?, refreshToken: String?, expiresIn: Double?, expiresAt: Double?
    let user: HostedAuthUser?
    let id: String? // Confirmation-required signup can return a bare user.
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", refreshToken = "refresh_token", expiresIn = "expires_in", expiresAt = "expires_at", user, id
    }
}
private struct HostedFailure: Decodable {
    let code: String?, errorCode: String?, message: String?, msg: String?, error: String?, errorDescription: String?
    enum CodingKeys: String, CodingKey {
        case code, message, msg, error, errorCode = "error_code", errorDescription = "error_description"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        code = try? c.decode(String.self,forKey:.code)
        errorCode = try? c.decode(String.self,forKey:.errorCode)
        message = try? c.decode(String.self,forKey:.message)
        msg = try? c.decode(String.self,forKey:.msg)
        error = try? c.decode(String.self,forKey:.error)
        errorDescription = try? c.decode(String.self,forKey:.errorDescription)
    }
}
private struct HostedSession: Codable {
    let identity: String // Local session generation, not an HTTP credential.
    let accessToken: String, refreshToken: String, userID: String, email: String
    let expiresAt: Double
}

@MainActor final class SocialTransport {
    let origin: URL
    private let hosted: SocialHostedConfig?
    private let session: URLSession
    private var hostedSession: HostedSession?
    private var hostedRefresh: Task<HostedSession,Error>?
    var managedAuth: Bool { hosted != nil }

    init(_ origin: URL, hosted: SocialHostedConfig? = nil) {
        self.origin = origin
        // A publishable key must never be sent to a manually selected server.
        self.hosted = hosted?.origin == origin ? hosted : nil
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config, delegate: SocialNoRedirect(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }
    func request<T: Decodable>(_ method: String, _ parts: [String], token: String? = nil, json: [String:Any]? = nil, after: Int? = nil) async throws -> T {
        // Opaque IDs from the server must not be able to escape /v1 or become new components.
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) }) else { throw SocialError.invalidResponse }
        if hosted != nil {
            guard let token else { throw SocialError.http(401,"") }
            let current = try await managedAccess(token)
            do {
                let value: T = try await rpc(method,parts,access:current.accessToken,json:json,after:after)
                guard hostedSession?.identity == token else { throw CancellationError() }
                return value
            } catch SocialError.http(401, _) {
                // A rejected JWT request did not authorize the mutation. Retry
                // once with a refreshed session, never retry other errors.
                let fresh = try await managedAccess(token,rejectedAccess:current.accessToken)
                let value: T = try await rpc(method,parts,access:fresh.accessToken,json:json,after:after)
                guard hostedSession?.identity == token else { throw CancellationError() }
                return value
            }
        }
        var url = origin.appendingPathComponent("v1")
        for part in parts { url.appendPathComponent(part) }
        if let after {
            guard after >= 0, method == "GET", parts == ["summaries"],
                  var components = URLComponents(url:url,resolvingAgainstBaseURL:false) else { throw SocialError.invalidResponse }
            components.queryItems = [URLQueryItem(name:"after", value:String(after))]
            guard let withQuery = components.url else { throw SocialError.invalidResponse }
            url = withQuery
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, data.count <= 4 * 1024 * 1024 else { throw SocialError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw SocialError.http(http.statusCode, (try? JSONDecoder().decode(SocialFailure.self, from: data).error) ?? "")
        }
        guard let object = try? JSONDecoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data) else {
            throw SocialError.invalidResponse
        }
        return object
    }

    /// Read only the managed session for this exact project. No passwords,
    /// tokens or refresh credentials are stored in UserDefaults or logs.
    func restoreManagedSession() throws -> String? {
        guard hosted != nil else { return nil }
        if let hostedSession { return hostedSession.identity }
        guard let saved = try SocialKeychain.read(origin,managed:true),
              let data = saved.data(using:.utf8) else { return nil }
        guard let decoded = try? JSONDecoder().decode(HostedSession.self,from:data),
              !decoded.identity.isEmpty, !decoded.accessToken.isEmpty, !decoded.refreshToken.isEmpty,
              UUID(uuidString:decoded.userID) != nil, !decoded.email.isEmpty, decoded.expiresAt.isFinite else {
            try SocialKeychain.delete(origin,managed:true); return nil
        }
        hostedSession = decoded; return decoded.identity
    }

    /// Returns nil for an email-confirmation-required signup; only an actual
    /// Auth session is saved. Email confirmation links never supply credentials
    /// to this client or auto-enable any social feature.
    func managedSignIn(email: String,password: String,register: Bool) async throws -> String? {
        guard hosted != nil, hostedSession == nil else { throw SocialError.invalidResponse }
        let cleanEmail = email.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleanEmail.isEmpty, cleanEmail.utf8.count <= 320, !password.isEmpty else { throw SocialError.http(400,"Enter your email and password.") }
        let result: HostedAuthResponse = try await hostedRequest(path:register ? ["auth","v1","signup"] : ["auth","v1","token"],
            query:register ? [] : [URLQueryItem(name:"grant_type",value:"password")], access:nil, body:["email":cleanEmail,"password":password], auth:true)
        if register && result.accessToken == nil && result.refreshToken == nil {
            guard result.id != nil || result.user?.id != nil else { throw SocialError.invalidResponse }
            return nil
        }
        let signed = try parseSession(result,identity:UUID().uuidString,fallbackEmail:cleanEmail)
        do { try saveManaged(signed) }
        catch { try? await revokeManaged(signed); throw error }
        hostedSession = signed; return signed.identity
    }

    /// Dispose local access before the best-effort server logout. A refresh
    /// already in flight cannot resurrect Keychain data after this call.
    func forgetManagedSession() throws {
        try SocialKeychain.delete(origin,managed:true)
        hostedSession = nil; hostedRefresh?.cancel(); hostedRefresh = nil
    }
    func managedSignOut(localCleared: () -> Void) async throws {
        let previous = hostedSession
        try forgetManagedSession(); localCleared()
        if let previous { try await revokeManaged(previous) }
    }
    func managedDeleteAccount(identity: String,password: String) async throws {
        guard let current = hostedSession, current.identity == identity else { throw SocialError.http(401,"") }
        let result: HostedAuthResponse = try await hostedRequest(path:["auth","v1","token"],
            query:[URLQueryItem(name:"grant_type",value:"password")],access:nil,body:["email":current.email,"password":password],auth:true)
        let fresh = try parseSession(result,identity:UUID().uuidString,fallbackEmail:current.email)
        guard fresh.userID == current.userID else { try? await revokeManaged(fresh); throw SocialError.invalidResponse }
        do {
            let _: SocialAck = try await rpc("DELETE",["me"],access:fresh.accessToken,json:["confirm":true],after:nil)
        } catch {
            try? await revokeManaged(fresh); throw error
        }
    }

    private func saveManaged(_ value: HostedSession) throws {
        let encoded = try JSONEncoder().encode(value)
        guard let text = String(data:encoded,encoding:.utf8) else { throw SocialError.secureStorage }
        try SocialKeychain.write(text,at:origin,managed:true)
    }
    private func parseSession(_ result: HostedAuthResponse, identity: String, fallbackEmail: String, expectedUser: String? = nil) throws -> HostedSession {
        guard let access = result.accessToken, !access.isEmpty, let refresh = result.refreshToken, !refresh.isEmpty,
              let user = result.user?.id ?? expectedUser, UUID(uuidString:user) != nil,
              expectedUser == nil || user == expectedUser else { throw SocialError.invalidResponse }
        let now = Date().timeIntervalSince1970
        let expiration = result.expiresAt ?? (now + (result.expiresIn ?? 0))
        guard expiration.isFinite, expiration > now else { throw SocialError.invalidResponse }
        return HostedSession(identity:identity,accessToken:access,refreshToken:refresh,userID:user,
            email:result.user?.email ?? fallbackEmail,expiresAt:expiration)
    }
    private func managedAccess(_ identity: String, rejectedAccess: String? = nil) async throws -> HostedSession {
        guard let old = hostedSession, old.identity == identity else { throw SocialError.http(401,"") }
        if let running = hostedRefresh { return try await running.value }
        if old.expiresAt > Date().timeIntervalSince1970 + 60 && (rejectedAccess == nil || rejectedAccess != old.accessToken) { return old }
        // One refresh at a time: Supabase refresh tokens rotate. A simultaneous
        // poll and publish must never race to reuse a token.
        let task = Task<HostedSession,Error> { @MainActor in
            let result: HostedAuthResponse = try await self.hostedRequest(path:["auth","v1","token"],
                query:[URLQueryItem(name:"grant_type",value:"refresh_token")],access:nil,body:["refresh_token":old.refreshToken],auth:true,refreshing:true)
            let next = try self.parseSession(result,identity:old.identity,fallbackEmail:old.email,expectedUser:old.userID)
            guard !Task.isCancelled, self.hostedSession?.identity == identity else {
                try? await self.revokeManaged(next); throw CancellationError()
            }
            do { try self.saveManaged(next) }
            catch {
                // Never pretend a rotating session is durably saved if Keychain
                // rejected the write; invalidate the local generation instead.
                try? self.forgetManagedSession()
                self.hostedSession = nil; self.hostedRefresh = nil
                try? await self.revokeManaged(next)
                throw error
            }
            self.hostedSession = next; return next
        }
        hostedRefresh = task
        defer { if hostedSession?.identity == identity { hostedRefresh = nil } }
        return try await task.value
    }
    private func revokeManaged(_ old: HostedSession) async throws {
        // First clear this authenticated session's sharing lease if reachable.
        let _: SocialAck? = try? await rpc("DELETE",["session"],access:old.accessToken,json:nil,after:nil)
        let _: SocialAck = try await hostedRequest(path:["auth","v1","logout"],
            query:[URLQueryItem(name:"scope",value:"local")],access:old.accessToken,body:nil,auth:true)
    }
    private func rpc<T: Decodable>(_ method: String,_ parts: [String],access: String,json: [String:Any]?,after: Int?) async throws -> T {
        var query: [String:String] = [:]
        if let after {
            guard after >= 0, method == "GET", parts == ["summaries"] else { throw SocialError.invalidResponse }
            query["after"] = String(after)
        }
        return try await hostedRequest(path:["rest","v1","rpc","veloq_social"],query:[],access:access,
            body:["p_method":method,"p_path":parts.joined(separator:"/"),"p_query":query,"p_body":json ?? [:]],auth:false)
    }
    private func hostedRequest<T: Decodable>(path: [String],query: [URLQueryItem],access: String?,body: [String:Any]?,auth: Bool,refreshing: Bool = false) async throws -> T {
        guard let hosted, hosted.origin == origin else { throw SocialError.noService }
        var url = origin
        for part in path { url.appendPathComponent(part) }
        if !query.isEmpty {
            guard var components = URLComponents(url:url,resolvingAgainstBaseURL:false) else { throw SocialError.invalidResponse }
            components.queryItems = query
            guard let withQuery = components.url else { throw SocialError.invalidResponse }
            url = withQuery
        }
        var request = URLRequest(url:url); request.httpMethod = "POST"
        request.setValue(hosted.publishableKey,forHTTPHeaderField:"apikey")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        if let access { request.setValue("Bearer " + access,forHTTPHeaderField:"Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject:body); request.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, data.count <= 4*1024*1024 else { throw SocialError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let failure = try? JSONDecoder().decode(HostedFailure.self,from:data)
            let code = failure?.errorCode ?? failure?.code ?? ""
            if auth {
                if refreshing && (http.statusCode == 400 || http.statusCode == 401 || http.statusCode == 403) { throw SocialError.http(401,"") }
                if code == "email_not_confirmed" { throw SocialError.http(400,"Confirm your email, then sign in again.") }
                if code == "invalid_credentials" { throw SocialError.http(401,"") }
                if http.statusCode >= 500 { throw SocialError.http(http.statusCode,"Account service unavailable. Try again later.") }
                throw SocialError.http(http.statusCode,"Account request could not be completed. Check your email or password and try again.")
            }
            // Only intentionally authored RPC errors reach the screen. Do not
            // expose SQL/permission details from other PostgREST errors.
            if code.hasPrefix("PT") { throw SocialError.http(http.statusCode,failure?.message ?? failure?.error ?? "") }
            if failure?.error != nil && code.isEmpty { throw SocialError.http(http.statusCode,failure?.error ?? "") }
            if http.statusCode == 401 { throw SocialError.http(401,"") }
            throw SocialError.http(http.statusCode == 404 ? 503 : http.statusCode,"Crew service unavailable. Try again later.")
        }
        guard let value = try? JSONDecoder().decode(T.self,from:data.isEmpty ? Data("{}".utf8) : data) else { throw SocialError.invalidResponse }
        return value
    }
}

enum SocialKeychain {
    private static func key(_ origin: URL, managed: Bool) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: managed ? "app.veloq.social.hosted.session.v1" : "app.veloq.social.session.v1",
         kSecAttrAccount as String: origin.absoluteString]
    }
    static func read(_ origin: URL, managed: Bool = false) throws -> String? {
        var query = key(origin,managed:managed); query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw SocialError.secureStorage
        }
        return token
    }
    static func write(_ token: String, at origin: URL, managed: Bool = false) throws {
        let query = Self.key(origin,managed:managed)
        let values: [String: Any] = [kSecValueData as String: Data(token.utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw SocialError.secureStorage }
        } else if status != errSecSuccess { throw SocialError.secureStorage }
    }
    static func delete(_ origin: URL, managed: Bool = false) throws {
        let status = SecItemDelete(key(origin,managed:managed) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SocialError.secureStorage }
    }
}

