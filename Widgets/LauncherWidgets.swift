import SwiftUI
import WidgetKit

// The cards are honest launchers, not simulated telemetry. The extension
// has no App Group, remote backend, sensor, or access to the private logbook.
@main
struct VeloqWidgets: WidgetBundle {
    var body: some Widget {
        VeloqDriveActivityWidget()
        QuickDriveWidget()
        VeloqShortcutsWidget()
    }
}

private struct LauncherEntry: TimelineEntry {
    let date: Date
}

private struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry {
        LauncherEntry(date: Date())
    }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
        completion(LauncherEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        // Static content, no polling and no periodic requests for data.
        completion(Timeline(entries: [LauncherEntry(date: Date())], policy: .never))
    }
}

private let launcherOrange = Color(red: 1, green: 0.41, blue: 0.16)

private struct LauncherBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(red: 0.13, green: 0.14, blue: 0.16), Color(red: 0.055, green: 0.06, blue: 0.07)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

struct QuickDriveWidget: Widget {
    var body: some WidgetConfiguration {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Building with the iOS 26 SDK lets us keep the phone-only
            // launcher out of CarPlay's preferred widget locations.
            return configuration.disfavoredLocations([.carPlay], for: [.systemSmall])
        } else {
            return configuration
        }
        #else
        // Xcode 16's iOS 18 SDK does not define WidgetLocation.carPlay.
        return configuration
        #endif
    }

    private var configuration: some WidgetConfiguration {
        StaticConfiguration(kind: "VeloqQuickDrive", provider: LauncherProvider()) { _ in
            QuickDriveCard()
        }
        .configurationDisplayName("Drive console")
        .description("Open the drive console. Recording starts only through your normal Veloq controls.")
        .supportedFamilies([.systemSmall])
    }
}

private struct QuickDriveCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("VELOQ")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(2)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Image(systemName: "steeringwheel")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(launcherOrange)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text("Open drive")
                .font(.headline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("Console")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Color.white)
        .containerBackground(for: .widget) { LauncherBackground() }
        .widgetURL(ShortcutDestination.drive.url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open Veloq drive console")
        .accessibilityHint("Does not start recording")
    }
}

struct VeloqShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VeloqLaunchers", provider: LauncherProvider()) { _ in
            ShortcutGrid()
        }
        .configurationDisplayName("Quick access")
        .description("Open your drive console, garage, history or recaps directly.")
        .supportedFamilies([.systemMedium])
    }
}

private struct ShortcutGrid: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("VELOQ")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(2)
                Spacer()
                Text("QUICK ACCESS")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(.secondary)
            VStack(spacing: 5) {
                HStack(spacing: 5) {
                    tile("Drive", icon: "steeringwheel", destination: .drive)
                    tile("Garage", icon: "car.side.fill", destination: .garage)
                }
                HStack(spacing: 5) {
                    tile("History", icon: "clock.arrow.circlepath", destination: .history)
                    tile("Recaps", icon: "chart.bar.xaxis", destination: .recaps)
                }
            }
        }
        .foregroundStyle(Color.white)
        .containerBackground(for: .widget) { LauncherBackground() }
        .widgetURL(ShortcutDestination.drive.url)
    }

    private func tile(_ label: String, icon: String, destination: ShortcutDestination) -> some View {
        Link(destination: destination.url) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(launcherOrange)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel("Open \(label)")
    }
}
