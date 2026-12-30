import SwiftUI

struct DriveStartOptions: View {
    @EnvironmentObject private var app: Recorder
    @State private var confirmAuto = false
    @State private var confirmCourse = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if app.detectionArmed {
                Label("Watching for this trip", systemImage: "waveform.path.ecg").font(.subheadline.bold())
                Text("Keep Veloq open. No route is being saved yet. Once the phone detects sustained vehicle motion, normal recording starts.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Cancel automatic start") { app.cancelAutomaticStart() }
                    .accessibilityIdentifier("cancel-auto-start")
            } else {
                Menu {
                    if !app.laboratory {
                        Button("Arm automatic start", systemImage: "waveform.path.ecg") { confirmAuto = true }
                    }
                    Button("Record a closed-course session", systemImage: "flag.checkered") { confirmCourse = true }
                } label: { Label("Trip options", systemImage: "ellipsis.circle") }
                    .disabled(app.waiting || !app.storeReady)
                    .accessibilityIdentifier("trip-options")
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
