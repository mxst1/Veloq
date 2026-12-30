import SwiftUI
import UniformTypeIdentifiers

private struct SocialVaultChoice: Identifiable {
    let owner: String
    let drive: Drive?
    let remote: SocialSummary?
    var id: String { drive?.id.uuidString ?? remote?.id ?? "" }
}

struct SocialVaultView: View {
    @EnvironmentObject private var s: SocialStore
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.dismiss) private var dismiss
    @State private var choice: SocialVaultChoice?
    @State private var detailPresented = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Save a drive’s date, duration, and distance to your own account. A random drive ID links updates. Nothing is uploaded until you select a drive and confirm. Your route, speed, car and notes stay on this iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("Account",value:"@" + (s.user?.handle ?? ""))
                    Button("Refresh server list") { Task { await s.loadVault() } }.disabled(s.busy)
                    if s.busy { ProgressView() }
                }
                Section("Saved to this account") {
                    let items = s.summaries.values.filter { !$0.deleted }.sorted { ($0.startedAt ?? 0) > ($1.startedAt ?? 0) }
                    if items.isEmpty { Text(s.vaultLoaded ? "No server summaries yet." : "Refresh to see server summaries.").foregroundStyle(.secondary) }
                    ForEach(items) { item in
                        Button {
                            guard let me = s.user else { return }
                            choice = SocialVaultChoice(owner:me.id,drive:nil,remote:item); detailPresented = true
                        } label:{
                            VStack(alignment:.leading,spacing:4) {
                                Text(Date(timeIntervalSince1970:item.startedAt ?? 0).formatted(date:.abbreviated,time:.shortened))
                                Text(metrics(seconds:item.durationS,meters:item.distanceM)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.disabled(!s.vaultLoaded || s.busy)
                    }
                }
                Section("Choose a local drive") {
                    if recorder.history.isEmpty { Text("Finish a drive to save a summary.").foregroundStyle(.secondary) }
                    ForEach(recorder.history) { d in
                        Button {
                            guard let me = s.user else { return }
                            choice = SocialVaultChoice(owner:me.id,drive:d,remote:s.summaries[d.id.uuidString.lowercased()]); detailPresented = true
                        } label:{
                            VStack(alignment:.leading,spacing:4) {
                                Text(d.name)
                                Text(metrics(seconds:d.seconds,meters:d.distance)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.disabled(!s.vaultLoaded || s.busy)
                    }
                }
            }.navigationTitle("Saved summaries")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
            .task { await s.loadVault() }
            .confirmationDialog(choice?.drive == nil ? "Remove the server copy?" : "Save this summary to @" + (s.user?.handle ?? "") + "?",isPresented:$detailPresented,titleVisibility:.visible,presenting:choice) { c in
                if let d = c.drive {
                    Button("Save this summary") { Task { await s.saveSummary(d,expectedRevision:c.remote?.revision ?? 0,owner:c.owner) } }
                } else if let item = c.remote {
                    Button("Delete server copy",role:.destructive) { Task { await s.eraseSummary(item,owner:c.owner) } }
                }
                Button("Cancel",role:.cancel) {}
            } message:{ c in
                if let d = c.drive {
                    Text(d.started.formatted(date:.abbreviated,time:.shortened) + " · " + metrics(seconds:d.seconds,meters:d.distance) + ". No route or speed data will be sent.")
                } else { Text("Only this account's summary is removed. Drives on your iPhone are not affected.") }
            }.modifier(SocialSheetError())
        }
    }
    private func metrics(seconds:Double?,meters:Double?) -> String {
        let u = recorder.prefs.units
        return duration(seconds ?? 0) + " · " + reading(u.length(meters ?? 0),digits:2) + " " + u.distanceLabel
    }
}

struct SocialExportDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

