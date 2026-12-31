import Foundation

enum Theme: String, Codable, CaseIterable { case apex = "Apex", pure = "Pure", pulse = "Pulse" }
enum DialStyle: String, Codable, CaseIterable { case arc = "Arc", digital = "Digital", rail = "Horizontal" }

enum MapLook: String, Codable, CaseIterable {
    case midnight = "Midnight", mono = "Mono", pulse = "Pulse"
    // Keep the original wire values so existing Apple map choices survive upgrades.
    case standard = "Standard", dark = "Dark", satellite = "Satellite", perspective = "Perspective", simple = "Simplified"

    var isCustom: Bool {
        switch self {
        case .midnight, .mono, .pulse: return true
        default: return false
        }
    }
    var label: String { isCustom ? rawValue : "Apple " + rawValue }
    var detail: String {
        switch self {
        case .midnight: return "Carbon black with copper-red highways."
        case .mono: return "Black and white, with less visual clutter."
        case .pulse: return "Deep purple streets and violet highways."
        case .standard: return "Apple Maps' standard road display."
        case .dark: return "Apple Maps with dark appearance."
        case .satellite: return "Satellite imagery and roads."
        case .perspective: return "Tilted Apple Maps perspective."
        case .simple: return "Apple Maps with muted road detail."
        }
    }
}

/// An optional live-track accent independent of the instrument tint. The
/// history view keeps its existing measurement bands, which convey real data.
enum MapRouteAccent: String, Codable, CaseIterable {
    case red = "Coral", orange = "Orange", gold = "Gold", mint = "Mint", cyan = "Cyan"
    case blue = "Blue", violet = "Violet", pink = "Pink", white = "White"

    var label: String { rawValue }
    var hex: UInt32 {
        switch self {
        case .red: return 0xFF5057
        case .orange: return 0xFF783B
        case .gold: return 0xFFD45A
        case .mint: return 0x67E4AE
        case .cyan: return 0x51D5EC
        case .blue: return 0x7DAFFF
        case .violet: return 0xBCA0FF
        case .pink: return 0xFF89CD
        case .white: return 0xF5F7FA
        }
    }
}

enum MapFollowDistance: String, CaseIterable, Codable {
    case close, normal, wide

    var label: String {
        switch self { case .close: return "Close"; case .normal: return "Standard"; case .wide: return "Wide" }
    }
    /// Camera-to-subject distance, in meters. Not a map scale.
    var meters: Double {
        switch self { case .close: return 470; case .normal: return 850; case .wide: return 1_650 }
    }
}

enum TintChoice: String, Codable, CaseIterable { case theme = "Theme default", vermilion = "Orange", mint = "Mint", blue = "Blue" }
enum Instrument: String, Codable, CaseIterable {
    case distance = "Distance", elapsed = "Elapsed", mean = "Moving average", peak = "Peak speed", heading = "Heading",
         altitude = "Elevation", climb = "Ascent", acceleration = "Acceleration", brake = "Braking", lateral = "Lateral G"
}
struct Preferences: Codable {
    var onboarded = false
    var units = UnitSystem.metric
    var theme = Theme.apex
    var tint = TintChoice.theme
    var dial = DialStyle.arc
    var widgets: [Instrument] = [.distance, .elapsed, .mean, .altitude]
    var map = MapLook.midnight
    var mapDistance: MapFollowDistance?
    var boldRoute: Bool?
    var routeAccent: MapRouteAccent?
    // Never infer consent from a legacy or default-selected map style alone.
    var externalMapTilesAllowed: Bool?
    var headingUp = false
    var haptics = true
    var animations = true
    // Explicit local presentation consent, never inferred from map/appearance.
    var driveLiveActivityEnabled = false
    // Persistent foreground detection is explicit, local-only, and opt-in.
    var autoDriveEnabled = false
    var energySavingEnabled = true
    var activeVehicle: UUID?

    var usesExternalMapTiles: Bool { onboarded && map.isCustom && externalMapTilesAllowed == true }

    /// Settings may switch looks without silently opting in to a new provider.
    mutating func selectMap(_ look: MapLook) {
        map = look
        if !look.isCustom { externalMapTilesAllowed = false }
    }

    init() {}

    // Keep the cockpit.v1 record readable even if maps weren't configured on
    // an older version. Unknown new map values must not erase the dashboard.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? onboarded
        units = try c.decodeIfPresent(UnitSystem.self, forKey: .units) ?? units
        theme = try c.decodeIfPresent(Theme.self, forKey: .theme) ?? theme
        tint = try c.decodeIfPresent(TintChoice.self, forKey: .tint) ?? tint
        dial = try c.decodeIfPresent(DialStyle.self, forKey: .dial) ?? dial
        widgets = try c.decodeIfPresent([Instrument].self, forKey: .widgets) ?? widgets
        if let saved = try? c.decode(MapLook.self, forKey: .map) {
            map = saved
            externalMapTilesAllowed = saved.isCustom ? (try? c.decode(Bool.self, forKey: .externalMapTilesAllowed)) : nil
        }
        mapDistance = try? c.decode(MapFollowDistance.self, forKey: .mapDistance)
        boldRoute = try? c.decode(Bool.self, forKey: .boldRoute)
        routeAccent = try? c.decode(MapRouteAccent.self, forKey: .routeAccent)
        headingUp = try c.decodeIfPresent(Bool.self, forKey: .headingUp) ?? headingUp
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? haptics
        animations = try c.decodeIfPresent(Bool.self, forKey: .animations) ?? animations
        // A malformed or missing new field must neither opt in nor erase legacy settings.
        driveLiveActivityEnabled = (try? c.decode(Bool.self, forKey: .driveLiveActivityEnabled)) ?? false
        autoDriveEnabled = (try? c.decode(Bool.self, forKey: .autoDriveEnabled)) ?? false
        energySavingEnabled = (try? c.decode(Bool.self, forKey: .energySavingEnabled)) ?? true
        activeVehicle = try c.decodeIfPresent(UUID.self, forKey: .activeVehicle)
    }

    private enum CodingKeys: String, CodingKey {
        case onboarded, units, theme, tint, dial, widgets, map, mapDistance, boldRoute,
             routeAccent, externalMapTilesAllowed, headingUp, haptics, animations, driveLiveActivityEnabled, autoDriveEnabled, energySavingEnabled, activeVehicle
    }
}
