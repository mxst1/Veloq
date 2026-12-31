import SwiftUI

private enum RecordPage: String, CaseIterable {
    case overview = "Overview", badges = "Badges", vehicles = "Vehicles"
}

/// Retrospective, on-device driver record. There are no live achievement cues,
/// racing scores, timers, rewards for velocity, or network dependencies.
struct ProgressionView: View {
    @EnvironmentObject private var app: Recorder
    @Environment(\.palette) private var p
    @State private var page = RecordPage.overview

    var body: some View {
        let record = ProgressionSnapshot(drives: app.history, vehicles: app.garage)
        VStack(spacing: 0) {
            Picker("Driver record section", selection: $page) {
                ForEach(RecordPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("progression-section")
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    switch page {
                    case .overview: overview(record)
                    case .badges: badges(record)
                    case .vehicles: vehicles(record)
                    }
                }.padding(.horizontal, 18).padding(.bottom, 28)
            }.id(page)
        }
        .background(p.paper)
        .navigationTitle("Driver record")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    @ViewBuilder private func overview(_ record: ProgressionSnapshot) -> some View {
        milestonePanel(record)

        VStack(alignment: .leading, spacing: 13) {
            Caption("Lifetime").foregroundStyle(p.muted)
            totalsGrid(record.totals, scope: "lifetime", expanded: true)
            if record.totals.tripCount == 0 {
                Text("No completed trips with usable travel on record.")
                    .font(.footnote).foregroundStyle(p.muted)
            }
        }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Caption("This month").foregroundStyle(p.muted)
                Spacer()
                Text("UTC").font(.caption2.monospaced()).foregroundStyle(p.muted)
            }
            totalsGrid(record.thisMonth, scope: "month", expanded: false)
        }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))

        let pending = record.achievements.filter { !$0.isUnlocked }.prefix(2)
        if !pending.isEmpty {
            HStack {
                Text("Milestone progress").font(.headline)
                Spacer()
                Button("All badges") { page = .badges }.font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("progression-all-badges")
            }
            VStack(spacing: 0) {
                ForEach(Array(pending), id: \.id) { item in
                    AchievementRow(achievement: item).padding(14)
                    if item.id != pending.last?.id { Divider().overlay(p.line) }
                }
            }.background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        }

        Label("Your record is calculated from saved drives on this device. Deleting a drive removes its contribution.", systemImage: "lock.shield")
            .font(.footnote).foregroundStyle(p.muted)
    }

    private func milestonePanel(_ record: ProgressionSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .firstTextBaseline) {
                Caption("Milestones earned").foregroundStyle(p.muted)
                Spacer()
                Text("LOCAL").font(.caption2.monospaced().bold()).foregroundStyle(p.muted)
            }
            HStack(alignment: .center, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(record.unlockedCount.formatted()).font(.system(.largeTitle, design: .monospaced, weight: .bold))
                        .foregroundStyle(p.ink)
                    Text("/ \(record.achievements.count)").font(.title3.monospacedDigit()).foregroundStyle(p.muted)
                }
                Spacer(minLength: 0)
                RecordEmblem(symbol: "medal.fill", earned: record.unlockedCount > 0, size: 57)
            }
            ProgressView(value: Double(record.unlockedCount), total: Double(max(1, record.achievements.count)))
                .tint(p.accent).accessibilityLabel("Milestones earned")
                .accessibilityValue("\(record.unlockedCount) of \(record.achievements.count)")
                .accessibilityIdentifier("progression-milestones")
            Text("A personal log, not a competition.").font(.footnote).foregroundStyle(p.muted)
        }
        .padding(16)
        .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            Capsule().fill(p.accent).frame(width: 3).padding(.vertical, 14)
        }
    }

    @ViewBuilder private func badges(_ record: ProgressionSnapshot) -> some View {
        milestonePanel(record)
        let earned = record.achievements.filter { $0.isUnlocked }
        let pending = record.achievements.filter { !$0.isUnlocked }
        if !earned.isEmpty {
            badgeGroup("Earned", items: earned)
        }
        if !pending.isEmpty {
            badgeGroup("In progress", items: pending)
        }
        Text("Milestones reflect completed records, not speed or acceleration. There are no streaks to maintain.")
            .font(.footnote).foregroundStyle(p.muted)
    }

    private func badgeGroup(_ title: String, items: [DriveAchievement]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(items.count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(p.muted)
            }
            VStack(spacing: 0) {
                ForEach(items, id: \.id) { item in
                    AchievementRow(achievement: item).padding(14)
                    if item.id != items.last?.id { Divider().overlay(p.line) }
                }
            }.background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder private func vehicles(_ record: ProgressionSnapshot) -> some View {
        let active = record.vehicleStats.filter { !$0.isArchived }
        let archived = record.vehicleStats.filter { $0.isArchived }
        Text("Distance and time by vehicle, based on your saved trips.")
            .font(.subheadline).foregroundStyle(p.muted)
        if !active.isEmpty {
            Caption("Your garage").foregroundStyle(p.muted)
            ForEach(active, id: \.id) { vehicle in
                vehiclePanel(name: vehicle.name, tag: "Garage", symbol: "car.side.fill", totals: vehicle.totals,
                             identifier: "progression-vehicle-\(vehicle.id.uuidString)")
            }
        }
        if !archived.isEmpty {
            Caption("Archived vehicles").foregroundStyle(p.muted)
            ForEach(archived, id: \.id) { vehicle in
                vehiclePanel(name: vehicle.name, tag: "Archived", symbol: "archivebox", totals: vehicle.totals,
                             identifier: "progression-vehicle-\(vehicle.id.uuidString)")
            }
        }
        if record.unassignedTotals.tripCount > 0 {
            Caption("Without a vehicle").foregroundStyle(p.muted)
            vehiclePanel(name: "Unassigned", tag: "Saved trips", symbol: "road.lanes", totals: record.unassignedTotals,
                         identifier: "progression-unassigned")
        }
        if active.isEmpty && archived.isEmpty && record.unassignedTotals.tripCount == 0 {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "car.side").font(.title2).foregroundStyle(p.muted)
                Text("No vehicles on record").font(.headline)
                Text("Your garage and associated trip history will appear here.").font(.subheadline).foregroundStyle(p.muted)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("progression-empty-vehicles")
        }
    }

    private func vehiclePanel(name: String, tag: String, symbol: String, totals: RecordedDriveTotals, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(p.accent).frame(width: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Caption(tag).foregroundStyle(p.muted)
                    Text(name.isEmpty ? "Unnamed vehicle" : name).font(.headline)
                }
                Spacer(minLength: 0)
            }
            Divider().overlay(p.line)
            totalsGrid(totals, scope: identifier, expanded: false)
        }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
    }

    private func totalsGrid(_ totals: RecordedDriveTotals, scope: String, expanded: Bool) -> some View {
        let u = app.prefs.units
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), alignment: .leading)], alignment: .leading, spacing: 16) {
            DataCell(label: "Distance", value: reading(u.length(totals.distance), digits: 1), unit: u.distanceLabel)
                .accessibilityIdentifier("progression-\(scope)-distance")
            DataCell(label: "Drive time", value: duration(totals.seconds))
                .accessibilityIdentifier("progression-\(scope)-time")
            DataCell(label: "Recorded trips", value: totals.tripCount.formatted())
                .accessibilityIdentifier("progression-\(scope)-trips")
            if expanded {
                DataCell(label: "Recorded days", value: totals.recordedDays.formatted())
                DataCell(label: "Average outing", value: reading(u.length(totals.averageDistance), digits: 1), unit: u.distanceLabel)
                DataCell(label: "Ascent", value: reading(u.height(totals.climb)), unit: u.heightLabel)
            }
        }
    }
}

private struct AchievementRow: View {
    @Environment(\.palette) private var p
    let achievement: DriveAchievement

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RecordEmblem(symbol: achievement.symbol, earned: achievement.isUnlocked, size: 48)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(achievement.title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    if achievement.isUnlocked {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(p.accent)
                    } else {
                        Text("\(min(achievement.current, achievement.target)) / \(achievement.target)")
                            .font(.caption.monospacedDigit()).foregroundStyle(p.muted)
                    }
                }
                Text(achievement.detail).font(.caption).foregroundStyle(p.muted)
                if !achievement.isUnlocked {
                    ProgressView(value: achievement.fraction).tint(p.accent)
                        .accessibilityHidden(true)
                } else {
                    Caption("Earned").foregroundStyle(p.muted)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(achievement.title)
        .accessibilityValue(achievement.isUnlocked ? "Earned. \(achievement.detail)" : "\(min(achievement.current, achievement.target)) of \(achievement.target). \(achievement.detail)")
        .accessibilityIdentifier("progression-achievement-\(achievement.id)")
    }
}

private struct RecordEmblem: View {
    @Environment(\.palette) private var p
    let symbol: String
    let earned: Bool
    let size: CGFloat
    var body: some View {
        ZStack {
            Octagon().fill(earned ? p.accent.opacity(0.10) : p.paper)
            Octagon().strokeBorder(earned ? p.accent : p.line, lineWidth: 1.3)
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(earned ? p.accent : p.muted)
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Small chamfered stamp, matching the cockpit's industrial rather than
/// ornamental visual style. Kept as a vector shape for every display scale.
private struct Octagon: InsettableShape {
    var insetAmount: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let notch = min(box.width, box.height) * 0.22
        var path = Path()
        path.move(to: CGPoint(x: box.minX + notch, y: box.minY))
        for point in [
            CGPoint(x: box.maxX - notch, y: box.minY), CGPoint(x: box.maxX, y: box.minY + notch),
            CGPoint(x: box.maxX, y: box.maxY - notch), CGPoint(x: box.maxX - notch, y: box.maxY),
            CGPoint(x: box.minX + notch, y: box.maxY), CGPoint(x: box.minX, y: box.maxY - notch),
            CGPoint(x: box.minX, y: box.minY + notch)
        ] { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }
    func inset(by amount: CGFloat) -> some InsettableShape { Octagon(insetAmount: insetAmount + amount) }
}

#if DEBUG
/// Synthetic summaries only. The app calls this solely inside its explicitly
/// isolated UI-test launch branch, never against the user's real logbook.
@MainActor enum ProgressionFixture {
    static func seed(_ recorder: Recorder) {
        guard ProcessInfo.processInfo.arguments.contains("-ui-isolated"),
              ProcessInfo.processInfo.arguments.contains("-ui-progression-fixture"),
              recorder.storeReady, recorder.history.isEmpty, recorder.garage.isEmpty else { return }
        let coupe = Vehicle(nickname: "Weekend coupe")
        let town = Vehicle(nickname: "Town car")
        guard recorder.saveVehicle(coupe), recorder.saveVehicle(town) else { return }
        let archived = UUID()
        let anchor = Date().addingTimeInterval(-3_600)
        func save(_ offset: Int, car: UUID?, name: String, distance: Double, seconds: Double) {
            let started = anchor.addingTimeInterval(-Double(offset) * 86_400)
            let ended = started.addingTimeInterval(seconds)
            var drive = Drive(vehicleID: car, vehicleName: name, started: started, checkpoint: ended)
            drive.ended = ended
            drive.state = .finished
            drive.distance = distance
            drive.seconds = seconds
            drive.moving = seconds * 0.8
            recorder.edit(drive)
        }
        save(0, car: coupe.id, name: coupe.name, distance: 12_000, seconds: 1_200)
        save(2, car: coupe.id, name: coupe.name, distance: 18_000, seconds: 1_800)
        save(3, car: archived, name: "Prior hatch", distance: 5_000, seconds: 900)
        save(4, car: nil, name: "", distance: 3_000, seconds: 600)
        save(5, car: town.id, name: town.name, distance: 0, seconds: 300)
    }
}
#endif
