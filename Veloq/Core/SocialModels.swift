import Foundation

/// Deliberately contains no drive history, speed, heading, or vehicle identifiers.
struct SocialUser: Codable, Identifiable, Equatable {
    let id: String
    let handle: String
    let displayName: String
}
struct SocialFix: Codable, Equatable {
    let lat: Double
    let lon: Double
    let at: Double
    func isFresh(at now: Date, maxAge: Double = 30) -> Bool {
        (-90...90).contains(lat) && (-180...180).contains(lon)
            && (-1...maxAge).contains(now.timeIntervalSince1970 - at)
    }
}
struct SocialMember: Codable, Identifiable {
    let user: SocialUser
    let sharing: Bool
    let location: SocialFix?
    var id: String { user.id }
    func liveFix(at now: Date) -> SocialFix? {
        guard sharing, let location, location.isFresh(at: now) else { return nil }
        return location
    }
}
struct SocialParty: Codable, Identifiable {
    let id: String
    let name: String
    let code: String
    let hostID: String
    let expiresAt: Double
    let members: [SocialMember]
    func liveMembers(at now: Date) -> [SocialMember] {
        guard expiresAt > now.timeIntervalSince1970 else { return [] }
        return members.filter { $0.liveFix(at: now) != nil }
    }
}
struct SocialPreview: Codable {
    let name: String
    let host: SocialUser
    let memberCount: Int
    let memberNames: [String]?
    let expiresAt: Double
}
struct SocialFriends: Codable {
    var friends: [SocialUser] = []
    var incoming: [SocialUser] = []
    var outgoing: [SocialUser] = []
}
struct SocialAuth: Decodable { let token: String; let user: SocialUser }
struct SocialCurrent: Decodable { let party: SocialParty? }
struct SocialAck: Decodable {}
struct SocialFailure: Decodable { let error: String }
struct SocialSummary: Codable, Identifiable {
    let id: String
    let revision: Int
    let deleted: Bool
    let startedAt: Double?
    let durationS: Double?
    let distanceM: Double?
}
struct SocialSummaryPage: Decodable { let items: [SocialSummary]; let next: Int; let more: Bool }
/// Explicitly published fields only. A private Vehicle's photo, notes, year,
/// specifications, and linked drives can never be serialized by this type.
struct SocialGarageVehicle: Codable, Equatable, Identifiable {
    let id: String
    var label: String
    var make: String
    var model: String

    init(id: String, label: String, make: String, model: String) {
        self.id = id.lowercased()
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.make = make.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    init(vehicle: Vehicle) {
        self.init(id: vehicle.id.uuidString, label: vehicle.name, make: vehicle.make, model: vehicle.model)
    }
    var valid: Bool {
        UUID(uuidString: id) != nil && !label.isEmpty && [label, make, model].allSatisfy {
            $0.unicodeScalars.count <= 60 && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }
    }
    var detail: String { [make, model].filter { !$0.isEmpty }.joined(separator: " ") }
    var publishFields: [String: String] { ["label":label, "make":make, "model":model] }
}
struct SocialGarage: Codable { let vehicles: [SocialGarageVehicle] }
struct SocialFriendProfile: Codable { let user: SocialUser; let garage: [SocialGarageVehicle] }
struct SocialArchive: Codable {
    let user: SocialUser
    let friends: SocialFriends
    let summaries: [SocialSummary]
    let garage: [SocialGarageVehicle]?
}

enum SocialInvite {
    /// An incoming link can only pre-fill the preview. It cannot select a service, join, or publish.
    static func code(from url: URL) -> String? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.lowercased() == "veloq", c.host?.lowercased() == "party",
              c.user == nil, c.password == nil, c.port == nil, c.query == nil, c.fragment == nil,
              c.percentEncodedPath.first == "/" else { return nil }
        return normalize(String(c.percentEncodedPath.dropFirst()))
    }
    static func normalize(_ input: String) -> String? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.utf8.count == 8, raw.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
        }) else { return nil }
        return raw.uppercased()
    }
    static func link(for code: String) -> URL? {
        guard let safe = normalize(code) else { return nil }
        return URL(string: "veloq://party/" + safe)
    }
}

enum SocialEndpoint {
    /// Accept a server origin, never credentials, query, path or a server address from an invitation.
    static func origin(_ value: String, allowLocalHTTP: Bool) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\\"), !trimmed.contains("%"),
              var c = URLComponents(string: trimmed), let host = c.host?.lowercased(), !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path == "" || c.path == "/", c.port == nil || (1...65535).contains(c.port!) else { return nil }
        let scheme = c.scheme?.lowercased()
        guard scheme == "https" || (allowLocalHTTP && scheme == "http" && host == "127.0.0.1") else { return nil }
        c.scheme = scheme; c.host = host; c.path = ""
        if (scheme == "https" && c.port == 443) || (scheme == "http" && c.port == 80) { c.port = nil }
        return c.url
    }
}

/// Only a hosted Supabase project origin and its public publishable key may be
/// built into the app. Neither service secrets nor arbitrary hosts are accepted.
struct SocialHostedConfig: Equatable {
    let origin: URL
    let publishableKey: String

    init?(url: String, key: String) {
        guard let origin = SocialEndpoint.origin(url,allowLocalHTTP:false),
              origin.port == nil, let host = origin.host,
              host.hasSuffix(".supabase.co"),
              host.split(separator:".").count == 3,
              let project = host.split(separator:".").first, !project.isEmpty,
              project.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
              key.hasPrefix("sb_publishable_"), (24...512).contains(key.utf8.count),
              key.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        self.origin = origin; publishableKey = key
    }
}

