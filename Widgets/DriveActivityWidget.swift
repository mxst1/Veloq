import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

// This live activity has no networking, location access, App Groups or controls.
// Its only data is ActivityKit's last local, opt-in recording snapshot.
// The extension's @main WidgetBundle lives in LauncherWidgets.swift.
struct VeloqDriveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        // Swift's availability-dependent opaque return keeps the same activity
        // type on iOS 17, while iOS 18+ adds a small family used by CarPlay 26.
        if #available(iOS 18.0, *) {
            return configuration.supplementalActivityFamilies([.small])
        } else {
            return configuration
        }
    }

    private var configuration: ActivityConfiguration<DriveActivityAttributes> {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            DriveActivitySurface(context: context)
        } dynamicIsland: { context in
            let snapshot = DriveSnapshot(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DriveStatus(snapshot: snapshot)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    DistanceValue(snapshot: snapshot, size: 21)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        Text(snapshot.isStale ? "Last elapsed" : "Elapsed")
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        ElapsedValue(snapshot: snapshot, size: 19)
                    }
                }
            } compactLeading: {
                Image(systemName: snapshot.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(snapshot.tint)
                    .accessibilityLabel(Text(snapshot.status))
            } compactTrailing: {
                Text(snapshot.isStale ? "Stale" : snapshot.state.distanceText)
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .privacySensitive()
                    .accessibilityLabel(Text(snapshot.isStale ? "Update delayed" : "Last measured distance: " + snapshot.state.distanceText))
            } minimal: {
                Image(systemName: snapshot.icon)
                    .foregroundStyle(snapshot.tint)
                    .accessibilityLabel(Text(snapshot.status))
            }
            .keylineTint(snapshot.tint)
        }
    }
}

// Never let elapsed extrapolation outlive the 30-second snapshot lease.
// The system also delivers isStale when ActivityKit's staleDate expires.
private struct DriveSnapshot {
    let state: DriveActivityAttributes.ContentState
    let isStale: Bool
    let expiry: Date

    init(context: ActivityViewContext<DriveActivityAttributes>) {
        state = context.state
        expiry = state.updatedAt.addingTimeInterval(30)
        isStale = context.isStale || (state.phase == .recording && expiry <= Date())
    }

    var status: String {
        if isStale { return "Update delayed" }
        switch state.phase {
        case .recording: return "Recording"
        case .paused: return "Paused"
        case .finished: return "Drive complete"
        }
    }

    var icon: String {
        if isStale { return "clock.badge.exclamationmark" }
        switch state.phase {
        case .recording: return "record.circle"
        case .paused: return "pause.circle"
        case .finished: return "checkmark.circle"
        }
    }

    var tint: Color {
        if isStale { return .secondary }
        switch state.phase {
        case .recording: return Color(red: 0.92, green: 0.23, blue: 0.25)
        case .paused: return .secondary
        case .finished: return .primary
        }
    }

    var timerRange: ClosedRange<Date>? {
        guard !isStale, state.phase == .recording,
              let anchor = state.elapsedAnchor, anchor <= state.updatedAt,
              anchor < expiry else { return nil }
        return anchor...expiry
    }

    var frozenElapsed: String {
        let seconds = max(0, state.elapsedSeconds)
        let hours = seconds / 3600
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct DriveActivitySurface: View {
    let context: ActivityViewContext<DriveActivityAttributes>

    var body: some View {
        let snapshot = DriveSnapshot(context: context)
        if #available(iOS 18.0, *) {
            FamilyActivityView(snapshot: snapshot)
        } else {
            MediumActivityView(snapshot: snapshot)
        }
    }
}

@available(iOS 18.0, *)
private struct FamilyActivityView: View {
    @Environment(\.activityFamily) private var family
    let snapshot: DriveSnapshot

    var body: some View {
        if family == .small {
            // A low-density, passive CarPlay/Watch presentation, not an app
            // launcher or interactive driving overlay.
            VStack(alignment: .leading, spacing: 6) {
                DriveStatus(snapshot: snapshot)
                HStack(alignment: .top, spacing: 9) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last distance").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        DistanceValue(snapshot: snapshot, size: 20)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(snapshot.isStale ? "Last elapsed" : "Elapsed")
                            .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        ElapsedValue(snapshot: snapshot, size: 20)
                    }
                }
            }
            .padding(10)
        } else {
            MediumActivityView(snapshot: snapshot)
        }
    }
}

private struct MediumActivityView: View {
    let snapshot: DriveSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                DriveStatus(snapshot: snapshot)
                Spacer()
                Text("VELOQ")
                    .font(.system(.caption2, design: .default).weight(.heavy))
                    .tracking(2).foregroundStyle(.secondary)
            }
            Divider()
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LAST DISTANCE").font(.caption2.weight(.semibold)).tracking(0.7).foregroundStyle(.secondary)
                    DistanceValue(snapshot: snapshot, size: 28)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(snapshot.isStale ? "LAST ELAPSED" : "ELAPSED")
                        .font(.caption2.weight(.semibold)).tracking(0.7).foregroundStyle(.secondary)
                    ElapsedValue(snapshot: snapshot, size: 28)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if snapshot.isStale {
                Text("Last received snapshot")
                    .foregroundStyle(.secondary).font(.caption2)
            }
        }
        .padding(15)
    }
}

private struct DriveStatus: View {
    let snapshot: DriveSnapshot
    var body: some View {
        Label {
            Text(snapshot.status).font(.subheadline.weight(.semibold)).lineLimit(1)
                .minimumScaleFactor(0.7)
        } icon: {
            Image(systemName: snapshot.icon)
                .foregroundStyle(snapshot.tint)
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DistanceValue: View {
    let snapshot: DriveSnapshot
    let size: CGFloat

    var body: some View {
        Text(snapshot.state.distanceText)
            .font(.system(size: size, weight: .bold, design: .monospaced))
            .lineLimit(1).minimumScaleFactor(0.55)
            .privacySensitive()
            .accessibilityLabel(Text("Last measured distance: " + snapshot.state.distanceText))
    }
}

private struct ElapsedValue: View {
    let snapshot: DriveSnapshot
    let size: CGFloat

    var body: some View {
        Group {
            if let range = snapshot.timerRange {
                Text(timerInterval: range, pauseTime: range.upperBound, countsDown: false, showsHours: true)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(snapshot.frozenElapsed)
            }
        }
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .lineLimit(1).minimumScaleFactor(0.55)
        .privacySensitive()
    }
}
