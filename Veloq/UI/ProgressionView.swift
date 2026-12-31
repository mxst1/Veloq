import SwiftUI

private enum RecordPage: String, CaseIterable {
    case overview = "Overview", recaps = "Recaps", badges = "Badges", vehicles = "Vehicles"
}

/// Retrospective, on-device driver record. There are no live achievement cues,
/// racing scores, timers, rewards for velocity, or network dependencies.
struct ProgressionView: View {
    @EnvironmentObject private var app: Recorder
    @Environment(\.palette) private var p
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @State private var page: RecordPage
    @State private var recapPeriod = DriveRecapPeriod.week

    init(showRecaps: Bool = false) {
        _page = State(initialValue: showRecaps ? .recaps : .overview)
    }

    var body: some View {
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
                    case .recaps: recaps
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

    private var record: ProgressionSnapshot {
        ProgressionSnapshot(drives: app.history, vehicles: app.garage)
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

        Button { page = .recaps } label: {
            HStack(spacing: 14) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.title2.weight(.semibold)).foregroundStyle(p.accent)
                    .frame(width: 42, height: 42)
                    .background(p.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Driving recaps").font(.headline).foregroundStyle(p.ink)
                    Text("Your week and month at a glance.")
                        .font(.caption).foregroundStyle(p.muted)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(p.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).accessibilityIdentifier("progression-open-recaps")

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

    @ViewBuilder private var recaps: some View {
        Picker("Recap window", selection: $recapPeriod) {
            Text("Week").tag(DriveRecapPeriod.week)
            Text("Month").tag(DriveRecapPeriod.month)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("recap-window")

        if let recap = PeriodDriveRecap(drives: app.history, period: recapPeriod, calendar: localCalendar) {
            recapHero(recap)
            dailyPanel(recap)
            comparisonPanel(recap)
            Text("Only completed trips with usable travel count. Each trip is assigned to its local start date, including overnight drives. Future days are left blank; the comparison uses the same elapsed days and time in the previous period, capped at its end.")
                .font(.footnote).foregroundStyle(p.muted)
                .accessibilityIdentifier("recap-method")
            Label("Calculated locally from your saved logbook. Nothing is uploaded.", systemImage: "lock.shield")
                .font(.footnote).foregroundStyle(p.muted)
        } else {
            Text("Calendar recap unavailable. Your saved drives remain in History.")
                .font(.subheadline).foregroundStyle(p.muted)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var localCalendar: Calendar {
        var local = calendar
        local.timeZone = timeZone
        return local
    }

    private func dateRange(_ interval: DateInterval) -> String {
        let formatter = DateIntervalFormatter()
        formatter.calendar = localCalendar
        formatter.timeZone = timeZone
        formatter.dateTemplate = "MMM d, y"
        let finalInstant = max(interval.start, interval.end.addingTimeInterval(-0.001))
        return formatter.string(from: interval.start, to: finalInstant)
    }

    private func recapHero(_ recap: PeriodDriveRecap) -> some View {
        let totals = recap.current
        let units = app.prefs.units
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Caption(recap.period == .week ? "Week to date" : "Month to date")
                        .foregroundStyle(p.muted)
                        .accessibilityIdentifier("recap-period-heading")
                    Spacer()
                    Image(systemName: "calendar").foregroundStyle(p.accent)
                        .accessibilityHidden(true)
                }
                Text(dateRange(recap.interval))
                    .font(.subheadline.weight(.medium)).foregroundStyle(p.ink)
                    .accessibilityIdentifier("recap-period-range")
            }
            VStack(alignment: .leading, spacing: 7) {
                Caption("Recorded distance").foregroundStyle(p.muted)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(reading(units.length(totals.distance), digits: 1))
                        .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                        .foregroundStyle(p.ink)
                        .minimumScaleFactor(0.55).lineLimit(1)
                    Text(units.distanceLabel).font(.title3.weight(.medium)).foregroundStyle(p.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Recorded distance")
                .accessibilityValue("\(reading(units.length(totals.distance), digits: 1)) \(units.distanceLabel)")
                .accessibilityIdentifier("recap-current-distance")
            }
            Divider().overlay(p.line)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), alignment: .leading)], alignment: .leading, spacing: 16) {
                DataCell(label: "Trips", value: totals.tripCount.formatted())
                    .accessibilityIdentifier("recap-current-trips")
                DataCell(label: "Drive time", value: duration(totals.seconds))
                DataCell(label: "Recorded days", value: totals.recordedDays.formatted())
                DataCell(label: "Avg. trip", value: reading(units.length(totals.averageDistance), digits: 1), unit: units.distanceLabel)
                    .accessibilityLabel("Average trip distance")
            }
            if totals.tripCount == 0 {
                Text("No measured trips in this period.")
                    .font(.footnote).foregroundStyle(p.muted)
                    .accessibilityIdentifier("recap-empty-period")
            }
        }
        .padding(16)
        .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            Capsule().fill(p.accent).frame(width: 3).padding(.vertical, 14)
        }
    }

    private func dailyPanel(_ recap: PeriodDriveRecap) -> some View {
        let units = app.prefs.units
        let chartMax = max(1, recap.days.map(\.totals.distance).max() ?? 0)
        let dateStyle = Date.FormatStyle().month(.abbreviated).day().weekday(.abbreviated)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Daily distance").font(.headline)
                Spacer()
                Text("\(reading(units.length(recap.days.map(\.totals.distance).max() ?? 0), digits: 1)) \(units.distanceLabel) max")
                    .font(.caption.monospacedDigit()).foregroundStyle(p.muted)
            }
            HStack(alignment: .bottom, spacing: recap.period == .week ? 7 : 2) {
                ForEach(recap.days) { day in
                    VStack(spacing: 6) {
                        GeometryReader { geometry in
                            RoundedRectangle(cornerRadius: recap.period == .week ? 3 : 1.5)
                                .fill(day.isFuture ? p.line.opacity(0.24) : (day.totals.distance > 0 ? p.accent : p.line))
                                .frame(height: max(day.totals.distance == 0 ? 2 : 4,
                                                   geometry.size.height * CGFloat(day.totals.distance / chartMax)))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                        .frame(height: 74)
                        if recap.period == .week {
                            Text(day.date.formatted(.dateTime.weekday(.narrow)))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(day.isFuture ? p.muted.opacity(0.5) : p.muted)
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(dateStyle))
                    .accessibilityValue(day.isFuture ? "Future date" :
                        "\(reading(units.length(day.totals.distance), digits: 1)) \(units.distanceLabel), \(day.totals.tripCount) trips")
                }
            }
            .accessibilityIdentifier("recap-daily-chart")
            if recap.period == .month {
                HStack {
                    Text("Day 1")
                    Spacer()
                    Text("Day \(recap.days.count)")
                }
                .font(.caption2.monospacedDigit()).foregroundStyle(p.muted)
                .accessibilityHidden(true)
            }
            Text("Each bar is one local calendar day.")
                .font(.caption).foregroundStyle(p.muted)
            let recorded = recap.days.filter { $0.totals.tripCount > 0 }
            if !recorded.isEmpty {
                Divider().overlay(p.line)
                DisclosureGroup("Daily breakdown") {
                    VStack(spacing: 10) {
                        ForEach(recorded) { day in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(day.date.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated)))
                                        .font(.subheadline.weight(.medium))
                                    Text(day.totals.tripCount == 1 ? "1 trip" : "\(day.totals.tripCount) trips")
                                        .font(.caption).foregroundStyle(p.muted)
                                }
                                Spacer(minLength: 6)
                                Text("\(reading(units.length(day.totals.distance), digits: 1)) \(units.distanceLabel)")
                                    .font(.subheadline.monospacedDigit())
                            }
                            if day.id != recorded.last?.id { Divider().overlay(p.line) }
                        }
                    }.padding(.top, 10)
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("recap-daily-breakdown")
            }
        }
        .padding(16)
        .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    private func comparisonPanel(_ recap: PeriodDriveRecap) -> some View {
        let units = app.prefs.units
        let previous = recap.previous, current = recap.current
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Period comparison").font(.headline)
                Text("Same portion of last \(recap.period.rawValue)")
                    .font(.subheadline).foregroundStyle(p.muted)
                Text(recap.comparisonInterval.duration > 0 ? dateRange(recap.comparisonInterval) : "No elapsed time yet")
                    .font(.caption).foregroundStyle(p.muted)
                    .accessibilityIdentifier("recap-previous-range")
            }
            HStack {
                Text(" ").frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                Caption("Current").foregroundStyle(p.accent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Caption("Previous").foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            comparisonRow("Distance", now: reading(units.length(current.distance), digits: 1) + " " + units.distanceLabel,
                          prior: reading(units.length(previous.distance), digits: 1) + " " + units.distanceLabel,
                          identifier: "recap-compare-distance")
            Divider().overlay(p.line)
            comparisonRow("Trips", now: current.tripCount.formatted(), prior: previous.tripCount.formatted(),
                          identifier: "recap-compare-trips")
            Divider().overlay(p.line)
            comparisonRow("Drive time", now: duration(current.seconds), prior: duration(previous.seconds),
                          identifier: "recap-compare-time")
            Divider().overlay(p.line)
            comparisonRow("Recorded days", now: current.recordedDays.formatted(), prior: previous.recordedDays.formatted(),
                          identifier: "recap-compare-days")
            if previous.tripCount == 0 {
                Text("No measured trips in the comparison window.")
                    .font(.footnote).foregroundStyle(p.muted)
            }
        }
        .padding(16)
        .background(p.panel, in: RoundedRectangle(cornerRadius: 10))
    }

    private func comparisonRow(_ label: String, now: String, prior: String, identifier: String) -> some View {
        // Equal-width columns stay aligned with their headers at compact sizes.
        HStack(spacing: 6) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(p.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(now).font(.subheadline.weight(.semibold)).monospacedDigit()
                .minimumScaleFactor(0.65).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(prior).font(.subheadline).monospacedDigit().foregroundStyle(p.muted)
                .minimumScaleFactor(0.65).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("Current \(now); previous \(prior)")
        .accessibilityIdentifier(identifier)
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
