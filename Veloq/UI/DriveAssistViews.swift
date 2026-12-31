import SwiftUI

struct DriveStartOptions: View {
    @EnvironmentObject private var app: Recorder
    @State private var confirmAuto = false
    @State private var confirmCourse = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if app.detectionArmed {
                Label(app.prefs.autoDriveEnabled ? "Automatic detection ready" : "Watching for this trip", systemImage: "waveform.path.ecg").font(.subheadline.bold())
                Text(app.prefs.autoDriveEnabled
                     ? "Keep Veloq open. Motion-only detection is ready; detected trips stay private and need your review."
                     : "Keep Veloq open. No route is being saved yet. Once the phone detects sustained vehicle motion, normal recording starts.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button(app.prefs.autoDriveEnabled ? "Skip this trip" : "Cancel automatic start") {
                    if app.prefs.autoDriveEnabled { app.skipAutomaticTrip() }
                    else { app.cancelAutomaticStart() }
                }
                    .accessibilityIdentifier("cancel-auto-start")
            } else {
                Menu {
                    if !app.laboratory {
                        if app.prefs.autoDriveEnabled {
                            Button("Turn off automatic detection", systemImage: "waveform.slash") { app.setAutomaticDetectionEnabled(false) }
                            Button("Retry automatic detection", systemImage: "arrow.clockwise") { app.setAutomaticDetectionEnabled(true) }
                        } else {
                            Button("Arm automatic start", systemImage: "waveform.path.ecg") { confirmAuto = true }
                        }
                    }
                    Button("Record a closed-course session", systemImage: "flag.checkered") { confirmCourse = true }
                } label: { Label("Trip options", systemImage: "ellipsis.circle") }
                    .disabled(app.waiting || !app.storeReady)
                    .accessibilityIdentifier("trip-options")
                if app.prefs.autoDriveEnabled && !app.detectionArmed {
                    Text("Automatic detection is enabled. Open Veloq and allow Motion & Fitness and Location to watch for a trip.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .confirmationDialog("Arm the next trip?", isPresented: $confirmAuto, titleVisibility: .visible) {
            Button("Arm for this trip") { app.armAutomaticStart() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("While parked, keep Veloq open and the phone unlocked. For up to 15 minutes, it watches motion only. After 12 seconds of confident vehicle movement it starts saving a private GPS route. A passenger can trigger it too. Once recording, pause or end the drive normally; leaving the app before it starts cancels the watch.")
        }
        .confirmationDialog("At an authorized closed course?", isPresented: $confirmCourse, titleVisibility: .visible) {
            Button("I have permission · start session") { app.startCourseSession() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Select only while parked at a closed course with the operator’s permission. This records a local practice session, not a race. Timing estimates appear after you finish, never live. Do not use on public roads.")
        }
    }
}

struct CourseRecap: View {
    var runs: [CourseAnalysis.Run]
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Course review", systemImage: "flag.checkered").font(.headline)
            if runs.isEmpty {
                Text("No measurable launch. A result needs a stationary start and uninterrupted, precise receiver samples through the crossing.")
                    .font(.subheadline).foregroundStyle(p.muted)
            } else {
                ForEach(runs) { run in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(run.start.formatted(date: .omitted, time: .standard)).font(.caption.monospacedDigit()).foregroundStyle(p.muted)
                        LabeledContent("0–60 mph", value: range(run.sixty))
                        LabeledContent("¼ mile (straight line)", value: range(run.quarter))
                    }.font(.subheadline.monospacedDigit())
                }
                Text("Ranges bracket the sampled start and crossing using the receiver’s reported uncertainty. GPS estimates, not certified times; a dash means insufficient evidence.")
                    .font(.footnote).foregroundStyle(p.muted)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(p.panel, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("course-recap")
    }
    private func range(_ w: CourseAnalysis.Window?) -> String {
        guard let w else { return "—" }
        return reading(w.earliest, digits: 1) + "–" + reading(w.latest, digits: 1) + " s"
    }
}


/// This is not an ordinary end-drive dialog: the route remains outside history
/// and progression until the driver reviews it, including passenger mistakes.
struct AutomaticDriveReview: View {
    @EnvironmentObject var app: Recorder
    @Environment(\.palette) var p
    let drive: Drive
    @State private var vehicleID: UUID?
    @State private var discard = false
    @State private var confirm = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Review detected trip", systemImage: "checkmark.shield")
                .font(.headline).accessibilityIdentifier("auto-drive-review-title")
            Text("Were you driving? Phone motion can also detect a passenger, bus or train. This route is still private and is not in your history or stats. Review only when parked.")
                .font(.subheadline).foregroundStyle(p.muted)
            LabeledContent("Distance", value: reading(app.prefs.units.length(drive.distance), digits: 2) + " " + app.prefs.units.distanceLabel)
            LabeledContent("Recorded time", value: duration(drive.seconds))
            if !app.garage.isEmpty {
                Picker("Vehicle", selection: $vehicleID) {
                    Text("Unassigned").tag(nil as UUID?)
                    ForEach(app.garage) { Text($0.name).tag(Optional($0.id)) }
                }.accessibilityIdentifier("auto-drive-review-vehicle")
            }
            PrimaryAction(title: "I was driving · save trip", icon: "checkmark") { confirm = true }
                .accessibilityIdentifier("auto-drive-save")
            Button("Passenger or false detection · discard", role: .destructive) { discard = true }
                .frame(minHeight: 44).accessibilityIdentifier("auto-drive-discard")
            Button("Resume detected trip", action: app.startOrResume)
                .frame(minHeight: 44)
        }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 12))
            .onAppear { vehicleID = app.prefs.activeVehicle }
            .confirmationDialog("Save this as your own drive?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Confirm driving and save") { app.confirmAutomaticDrive(vehicleID: vehicleID) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Only confirm if you were the driver. This adds the route to your local history and stats.") }
            .confirmationDialog("Discard the private detected trip?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard detected trip", role: .destructive) { app.discardAutomaticDrive() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("The recorded route and its draft are removed from this iPhone.") }
    }
}

struct AutomaticDriveSettings: View {
    @EnvironmentObject var app: Recorder
    @State private var confirmEnable = false
    var body: some View {
        Form {
            Section {
                Toggle("Automatic drive detection", isOn: Binding(get: { app.prefs.autoDriveEnabled }, set: { enabled in
                    if enabled { confirmEnable = true }
                    else { app.setAutomaticDetectionEnabled(false) }
                })).accessibilityIdentifier("automatic-driving-toggle")
                if app.prefs.autoDriveEnabled {
                    Button("Check permissions") { app.setAutomaticDetectionEnabled(true) }
                }
            } header: {
                Text("Hands-free start")
            } footer: {
                Text("Off by default. Veloq watches motion only while open. After 12 seconds of confident vehicle movement it records a private draft, which can continue with the screen locked. Five minutes of reliably stopped GPS readings pauses for review; prolonged signal loss also pauses the draft. Confirm you were driving, resume, or discard when parked. No route, location, Live Activity or progress is shared automatically. It cannot detect who is driving or start when the app is closed.")
            }
            Section {
                Toggle("Recording battery saver", isOn: $app.prefs.energySavingEnabled)
                    .accessibilityIdentifier("recording-battery-saver")
            } header: {
                Text("Energy")
            } footer: {
                Text("On by default. Reduces motion-sensor frequency and redundant log writes in the background or in Low Power Mode. GPS accuracy and every accepted fix stay unchanged; closed-course recordings retain full sensor sampling.")
            }
        }.navigationTitle("Automatic drives").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Enable automatic trip detection?", isPresented: $confirmEnable, titleVisibility: .visible) {
                Button("Enable private detection") { app.setAutomaticDetectionEnabled(true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enable only while parked. A passenger can trigger recording. Veloq stores a private draft when it detects motion, and you decide whether to save it. Detection works while this app is open; no always-on location permission is requested.")
            }
    }
}
