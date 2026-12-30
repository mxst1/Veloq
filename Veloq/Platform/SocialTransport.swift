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

final class SocialTransport {
    let origin: URL
    private let session: URLSession
    init(_ origin: URL) {
        self.origin = origin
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
}

enum SocialKeychain {
    private static func key(_ origin: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.veloq.social.session.v1",
         kSecAttrAccount as String: origin.absoluteString]
    }
    static func read(_ origin: URL) throws -> String? {
        var query = key(origin); query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw SocialError.secureStorage
        }
        return token
    }
    static func write(_ token: String, at origin: URL) throws {
        let query = Self.key(origin)
        let values: [String: Any] = [kSecValueData as String: Data(token.utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw SocialError.secureStorage }
        } else if status != errSecSuccess { throw SocialError.secureStorage }
    }
    static func delete(_ origin: URL) throws {
        let status = SecItemDelete(key(origin) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SocialError.secureStorage }
    }
}

