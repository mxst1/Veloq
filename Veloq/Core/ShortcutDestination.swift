import Foundation

/// Navigation only. These routes can't carry location, credentials, a party
/// invite, an action such as starting a drive, or an arbitrary destination.
/// Built into the app and its WidgetKit extension from the same source.
enum ShortcutDestination: String, CaseIterable, Hashable, Sendable {
    case drive, garage, history, recaps

    var url: URL {
        // All cases are fixed ASCII path components, checked by unit tests.
        URL(string: "veloq://open/" + rawValue)!
    }

    static func from(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "veloq", parts.host?.lowercased() == "open",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath == parts.path,
              parts.path.first == "/" else { return nil }
        return Self(rawValue: String(parts.path.dropFirst()))
    }
}
