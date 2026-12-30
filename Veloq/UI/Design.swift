import SwiftUI

enum Theme: String, Codable, CaseIterable { case apex = "Apex", pure = "Pure", pulse = "Pulse" }
enum DialStyle: String, Codable, CaseIterable { case arc = "Arc", digital = "Digital", rail = "Horizontal" }
enum MapLook: String, Codable, CaseIterable { case standard = "Standard", dark = "Dark", satellite = "Satellite", perspective = "Perspective", simple = "Simplified" }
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
    var map = MapLook.standard
    // Optional so existing cockpit.v1 records decode without resetting the dashboard.
    var mapDistance: MapFollowDistance?
    var boldRoute: Bool?
    var headingUp = false
    var haptics = true
    var animations = true
    var activeVehicle: UUID?
}
struct Palette {
    var theme: Theme
    var tint: TintChoice
    var light: Bool
    var paper: Color { light ? Color(white: 0.955) : Color(red: 0.052, green: 0.059, blue: 0.066) }
    var panel: Color { light ? .white : Color(red: 0.093, green: 0.102, blue: 0.113) }
    var ink: Color { light ? Color(white: 0.08) : Color(white: 0.955) }
    var muted: Color { light ? Color(white: 0.34) : Color(red: 0.68, green: 0.69, blue: 0.71) }
    var line: Color { ink.opacity(0.18) }
    var accent: Color {
        switch tint {
        case .blue: return Color(red: 0.38, green: 0.69, blue: 1)
        case .mint: return Color(red: 0.45, green: 0.88, blue: 0.72)
        case .vermilion: return Color(red: 1, green: 0.58, blue: 0.30)
        case .theme:
            switch theme {
            case .apex: return Color(red: 1, green: 0.32, blue: 0.35)
            case .pure: return light ? Color(white: 0.14) : Color(white: 0.92)
            case .pulse: return Color(red: 0.31, green: 0.85, blue: 0.94)
            }
        }
    }
    var buttonInk: Color { light && theme == .pure && tint == .theme ? .white : Color(white: 0.045) }
}
private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette(theme: .apex, tint: .theme, light: false) }
extension EnvironmentValues {
    var palette: Palette { get { self[PaletteKey.self] } set { self[PaletteKey.self] = newValue } }
}
struct Caption: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text.uppercased()).font(.caption2.weight(.bold)).tracking(1.5) }
}
struct PrimaryAction: View {
    @Environment(\.palette) var p
    var title: String
    var icon: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack { Image(systemName: icon); Text(title).font(.headline); Spacer(); Image(systemName: "arrow.right") }
                .padding(.horizontal, 18).frame(minHeight: 54).background(p.accent, in: RoundedRectangle(cornerRadius: 7)).foregroundStyle(p.buttonInk)
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityIdentifier(title)
    }
}
struct Brand: View {
    @Environment(\.palette) var p
    var body: some View {
        HStack(spacing: 8) {
            Canvas { context, size in
                let w = size.width, h = size.height
                var path = Path()
                path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: w * 0.27, y: 0))
                path.addLine(to: .init(x: w * 0.40, y: h * 0.62)); path.addLine(to: .init(x: w * 0.72, y: 0))
                path.addLine(to: .init(x: w, y: 0)); path.addLine(to: .init(x: w * 0.47, y: h))
                path.addLine(to: .init(x: w * 0.24, y: h)); path.closeSubpath()
                context.fill(path, with: .color(p.accent))
            }.frame(width: 25, height: 19)
            Text("VELOQ").font(.system(size: 21, weight: .black)).italic().tracking(1.8)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Veloq")
    }
}
func reading(_ value: Double?, digits: Int = 0) -> String {
    guard let value, value.isFinite else { return "—" }
    return value.formatted(.number.precision(.fractionLength(digits)))
}
func duration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    return total < 3600 ? String(format: "%d:%02d", total / 60, total % 60)
        : String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
}
struct DataCell: View {
    @Environment(\.palette) var p
    let label: String
    let value: String
    var unit = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Caption(label).foregroundStyle(p.muted)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value).font(.title3.weight(.semibold)).monospacedDigit()
                Text(unit).font(.caption).foregroundStyle(p.muted)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityValue([value, unit].filter { !$0.isEmpty }.joined(separator: " "))
    }
}

