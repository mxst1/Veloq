import SwiftUI
import MapKit
import UniformTypeIdentifiers
import UIKit

/// Crew features are entirely optional; the local recorder does not need this view or a network.
struct SocialHub: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.palette) private var p
    @State private var showServer = false
    @State private var showAuth = false
    @State private var showAccount = false
    @State private var showJoin = false
    @State private var showFriends = false
    @State private var showVault = false
    @State private var askLeave = false
    @State private var askShare = false
    @State private var code = ""
    @State private var copiedCode: String?
    private var moving: Bool {
        recorder.current?.state == .recording && (recorder.fresh(Date())?.speed ?? .infinity) > 1.2
    }
    var body: some View {
        if recorder.laboratory {
            ContentUnavailableView("Crew is offline in the replay lab",systemImage:"lock",description:Text("Replay data is local and never shared."))
        } else { hubBody }
    }
    private var hubBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                HStack { Caption("Group drives"); Spacer(); Label("Private", systemImage:"lock.fill").font(.caption.weight(.semibold)) }.foregroundStyle(p.muted)
                Text("Crew").font(.system(.largeTitle, design:.rounded).weight(.heavy)).tracking(-1)
                if moving {
                    Label("Manage your crew when parked. You can always stop sharing.", systemImage:"steeringwheel").font(.footnote).foregroundStyle(p.muted)
                }
                if social.user != nil { signedIn }
                else { signedOut }
                if social.busy { ProgressView().accessibilityLabel("Contacting your server") }
            }.padding(18).frame(maxWidth:.infinity, alignment:.leading)
        }
        .background(p.paper).navigationTitle("Crew").toolbar(.hidden, for:.navigationBar)
        .onAppear { social.visible(true); checkLink() }
        .onDisappear { social.visible(false) }
        .onChange(of:social.pendingCode) { _, _ in checkLink() }
        .onChange(of:moving) { _, isMoving in
            if isMoving { showServer = false; showAuth = false; showAccount = false; showFriends = false; showVault = false; showJoin = false; askShare = false }
        }
        .onChange(of:social.user?.id) { _, value in if value != nil { showAuth = false; checkLink() } }
        .refreshable { await social.refresh(forceFriends:true) }
        .sheet(isPresented:$showServer) { SocialServerForm() }
        .sheet(isPresented:$showAuth) { SocialAuthForm() }
        .sheet(isPresented:$showAccount) { SocialAccountForm() }
        .sheet(isPresented:$showFriends) { SocialFriendsView() }
        .sheet(isPresented:$showVault) { SocialVaultView() }
        .sheet(isPresented:$showJoin) { SocialJoinForm(code:$code) }
        .alert("Crew", isPresented:Binding(get:{social.message != nil},set:{if !$0 { social.message = nil }})) {
            Button("OK") { social.message = nil }
        } message:{ Text(social.message ?? "") }
        .confirmationDialog("Share your location with this party?", isPresented:$askShare, titleVisibility:.visible) {
            Button("Share my live location") {
                if !moving { Task { await social.startSharing(for:recorder.current?.state == .recording ? recorder.current?.id : nil) } }
            }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("Only fresh fixes from an active drive are sent to this server while Veloq is open. Party members can see the latest pin. Your route history is not shared.") }
        .confirmationDialog(isHost ? "End the party for everyone?" : "Leave this party?", isPresented:$askLeave,titleVisibility:.visible) {
            Button(isHost ? "End party" : "Leave party",role:.destructive) { Task { await social.leave() } }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("Your location sharing stops immediately on this iPhone.") }
    }
    private var isHost: Bool { social.party?.hostID == social.user?.id && social.user != nil }
    private func checkLink() {
        guard !social.pendingCode.isEmpty else { return }
        code = social.pendingCode
        if !moving && social.user != nil && social.party == nil { showJoin = true }
    }
    @ViewBuilder private var signedOut: some View {
        SocialPanel {
            Image(systemName:"person.2.fill").font(.title).foregroundStyle(p.accent)
            Text("One invite. One drive.").font(.title2.bold())
            Text("Meet up on a private map that expires after the drive. Joining a party never turns on location sharing.")
                .font(.subheadline).foregroundStyle(p.muted)
            Divider()
            if social.isolated {
                Label("Network features are off in this test session.",systemImage:"lock").font(.footnote).accessibilityIdentifier("crew-offline-test")
            } else if social.hasSession {
                Label("Your saved sign-in is on this iPhone. Reconnect to load your crew.",systemImage:"wifi.slash").font(.footnote)
                Button("Retry connection") { Task { await social.refresh(forceFriends:true) } }.disabled(moving)
                Button("Sign out on this iPhone",role:.destructive) { Task { await social.signOut() } }.disabled(social.busy || moving)
            } else if social.origin != nil {
                PrimaryAction(title:"Sign in or create account",icon:"person.crop.circle") { showAuth = true }.disabled(moving)
            } else {
                PrimaryAction(title:"Connect a server",icon:"network") { showServer = true }.disabled(moving)
            }
        }
        if !social.pendingCode.isEmpty {
            Label("Invite " + social.pendingCode + " is ready to preview after sign-in.",systemImage:"ticket").font(.footnote)
        }
        Text("Your garage and drive log work without an account.").font(.footnote).foregroundStyle(p.muted)
        if let origin = social.origin {
            HStack { Label(origin.host ?? "Crew server", systemImage:"server.rack").font(.caption)
                Spacer()
                if social.canChangeServer { Button("Change") { showServer = true }.font(.caption).disabled(moving) }
            }.foregroundStyle(p.muted)
        }
    }
    @ViewBuilder private var signedIn: some View {
        if let me = social.user {
            Button { showAccount = true } label:{
                HStack { Image(systemName:"person.crop.circle").font(.title2); VStack(alignment:.leading) {
                    Text(me.displayName).font(.headline); Text("@" + me.handle).font(.caption).foregroundStyle(p.muted)
                }; Spacer(); Image(systemName:"chevron.right").font(.caption) }
            }.buttonStyle(.plain).disabled(moving)
        }
        if !social.connected { Label("Server unavailable. Showing the last update.",systemImage:"wifi.slash").font(.footnote).foregroundStyle(p.muted) }
        if let party = social.party {
            if !social.pendingCode.isEmpty && social.pendingCode != party.code {
                Label("New invite saved. Leave your current party to preview it.",systemImage:"ticket").font(.footnote).foregroundStyle(p.muted)
            }
            partyCard(party)
        }
        else {
            SocialPanel {
                Caption("Temporary party").foregroundStyle(p.muted)
                Text("Who's driving?").font(.title2.bold())
                Text("Create a private party and send the invite, or preview a friend's code before joining.").font(.subheadline).foregroundStyle(p.muted)
                PrimaryAction(title:"Create party",icon:"person.2.badge.plus") { Task { await social.enter(create:true) } }.disabled(social.busy || moving)
                Button("Join by code") { showJoin = true }.buttonStyle(.bordered).disabled(social.busy || moving)
            }
        }
        Button { showFriends = true } label:{
            HStack { Label("Friends",systemImage:"person.2"); Spacer()
                if !social.friends.incoming.isEmpty { Text("\(social.friends.incoming.count) pending").font(.caption) }
                Image(systemName:"chevron.right").font(.caption) }.padding(.vertical,8)
        }.buttonStyle(.plain).disabled(moving)
        Divider()
        Button { showVault = true } label:{
            HStack { Label("Saved summaries",systemImage:"tray.full"); Spacer(); Image(systemName:"chevron.right").font(.caption) }
        }.buttonStyle(.plain).disabled(moving)
    }
    private func partyCard(_ party: SocialParty) -> some View {
        SocialPanel {
            HStack { Caption(isHost ? "Hosting" : "In party"); Spacer(); Text("Private").font(.caption) }.foregroundStyle(p.muted)
            Text(party.name).font(.title2.bold())
            HStack { Image(systemName:"clock"); Text("Expires " + Date(timeIntervalSince1970:party.expiresAt).formatted(date:.omitted,time:.shortened)) }.font(.footnote).foregroundStyle(p.muted)
            if let link = SocialInvite.link(for:party.code) {
                ShareLink(item:link, message:Text("Join my Veloq party. Code: " + party.code)) {
                    Label("Invite",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity,minHeight:42)
                }.buttonStyle(.borderedProminent).disabled(moving)
            }
            HStack {
                Caption("Join code"); Spacer(); Text(party.code).font(.headline.monospaced()).textSelection(.enabled)
                Button {
                    UIPasteboard.general.setItems([[UTType.plainText.identifier:party.code]],options:[
                        .localOnly:true, .expirationDate:Date(timeIntervalSince1970:party.expiresAt)
                    ])
                    copiedCode = party.code
                } label:{ Image(systemName:copiedCode == party.code ? "checkmark" : "square.on.square").frame(width:40,height:44) }
                .accessibilityLabel(copiedCode == party.code ? "Party code copied" : "Copy party code").disabled(moving)
            }
            Divider()
            SocialPartyMap(party:party)
            VStack(alignment:.leading,spacing:9) {
                ForEach(party.members) { m in
                    HStack {
                        Image(systemName:m.id == party.hostID ? "crown" : "person")
                        Text(m.user.displayName).font(.subheadline)
                        Spacer()
                        Text(m.sharing && m.location?.isFresh(at:Date()) == true ? "Live pin" : "No pin").font(.caption)
                    }
                }
            }
            Divider()
            Label(social.sharing ? "Your location sharing is on" : "Your location sharing is off",systemImage:social.sharing ? "location.fill" : "location.slash").font(.headline)
            if let note = social.shareNote { Text(note).font(.footnote).foregroundStyle(p.muted) }
            if social.sharing {
                Button("Stop sharing",role:.destructive) { social.stopSharing() }.buttonStyle(.borderedProminent)
            } else {
                Button("Share my live location") { askShare = true }.buttonStyle(.bordered).disabled(moving || social.busy)
            }
            Button(isHost ? "End party" : "Leave party",role:.destructive) { askLeave = true }.font(.footnote).disabled(social.busy)
        }
    }
}

private struct SocialPanel<Content: View>: View {
    @Environment(\.palette) private var p
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment:.leading,spacing:14) { content }
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(p.panel,in:RoundedRectangle(cornerRadius:12)).overlay { RoundedRectangle(cornerRadius:12).strokeBorder(p.line,lineWidth:0.5) }
    }
}

private struct SocialPartyMap: View {
    let party: SocialParty
    var body: some View {
        TimelineView(.periodic(from:.now, by:5)) { time in
            let pins = party.members.filter { $0.sharing && $0.location?.isFresh(at:time.date) == true }
            if pins.isEmpty {
                Label("No live pins. Everyone joins privately.",systemImage:"map").font(.footnote)
            } else {
                Map(interactionModes:[]) {
                    ForEach(pins) { member in
                        if let loc = member.location {
                            Marker(member.user.displayName,coordinate:CLLocationCoordinate2D(latitude:loc.lat,longitude:loc.lon))
                        }
                    }
                }.frame(height:180).clipShape(RoundedRectangle(cornerRadius:8)).accessibilityLabel("Party map, \(pins.count) live pins")
            }
        }
    }
}

private struct SocialServerForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    var body: some View {
        NavigationStack { Form {
            Section("Server address") {
                TextField("https://your-server.example",text:$address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Text("Use a Veloq server you or your group trusts. Its operator handles your sign-in and any location you explicitly share. A party invite never changes this address.").font(.footnote)
            }
            #if DEBUG && targetEnvironment(simulator)
            Section("Simulator development") {
                Button("Use server on this Mac") { address = "http://127.0.0.1:8765" }
                Text("Loopback is for a server on the simulator's Mac. A real iPhone needs a trusted HTTPS address.").font(.footnote)
            }
            #endif
        }.navigationTitle("Crew server").toolbar {
            ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement:.confirmationAction) { Button("Connect") { s.setServer(address); dismiss() }
                .disabled(SocialEndpoint.origin(address, allowLocalHTTP:SocialStore.localHTTP) == nil) }
        }.onAppear { address = s.origin?.absoluteString ?? "" } }
    }
}
private struct SocialAuthForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var registering = false
    @State private var handle = ""
    @State private var name = ""
    @State private var password = ""
    var body: some View {
        NavigationStack { Form {
            Picker("Account", selection:$registering) { Text("Sign in").tag(false); Text("Create account").tag(true) }.pickerStyle(.segmented)
            Section("Your account") {
                TextField("Handle",text:$handle).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                if registering { TextField("Display name",text:$name).textContentType(.nickname) }
                SecureField("Password",text:$password).textContentType(registering ? .newPassword : .password)
                if registering { Text("Handle: 3–24 letters, digits or underscores. Password: 12–128 characters.").font(.footnote) }
            }
            Section { Button(registering ? "Create account" : "Sign in") {
                Task { await s.signIn(handle:handle,password:password,displayName:registering ? name : nil); if s.user != nil { password = ""; dismiss() } }
            }.disabled(s.busy || handle.isEmpty || password.isEmpty || (registering && (name.isEmpty || password.count < 12))) }
            Text(s.origin?.absoluteString ?? "").font(.caption).foregroundStyle(.secondary)
        }.navigationTitle("Driver account").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } } }
        .modifier(SocialSheetError()) }
    }
}
struct SocialSheetError: ViewModifier {
    @EnvironmentObject private var s: SocialStore
    func body(content: Content) -> some View {
        content.alert("Crew",isPresented:Binding(get:{s.message != nil},set:{if !$0 { s.message = nil }})) {
            Button("OK") { s.message = nil }
        } message:{ Text(s.message ?? "") }
    }
}
private struct SocialAccountForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var password = ""
    @State private var deleting = false
    @State private var confirm = false
    @State private var exportDoc: SocialExportDocument?
    @State private var exporting = false
    var body: some View {
        NavigationStack { Form {
            Section("Profile") {
                LabeledContent("Handle",value:"@" + (s.user?.handle ?? ""))
                TextField("Display name",text:$name)
                Button("Save display name") { Task { await s.profile(name) } }.disabled(s.busy || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name == s.user?.displayName)
            }
            Section {
                Text(s.origin?.absoluteString ?? "").font(.caption)
                Button("Export account data") { Task {
                    if let data = await s.accountExport() { exportDoc = SocialExportDocument(data); exporting = true }
                } }.disabled(s.busy)
                Button("Sign out") { Task { await s.signOut(); if !s.hasSession { dismiss() } } }.disabled(s.busy)
                if deleting {
                    SecureField("Confirm password", text:$password).textContentType(.password)
                    Button("Permanently delete account",role:.destructive) { confirm = true }.disabled(s.busy || password.isEmpty)
                } else { Button("Delete account…",role:.destructive) { deleting = true } }
            } header:{ Text("Account") } footer:{ Text("Server account deletion removes its profile, friendships, memberships and saved summaries. Your local logbook stays on this iPhone.") }
        }.navigationTitle("Profile").onAppear { name = s.user?.displayName ?? "" }
        .fileExporter(isPresented:$exporting,document:exportDoc,contentType:.json,defaultFilename:"Veloq-account") { result in
            if case let .failure(error) = result { s.message = error.localizedDescription }
            exportDoc = nil
        }
        .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
        .confirmationDialog("Permanently delete your server account?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Delete account",role:.destructive) { Task { await s.deleteAccount(password:password); password = ""; if !s.hasSession { dismiss() } } }
            Button("Cancel",role:.cancel) {}
        }.modifier(SocialSheetError()) }
    }
}
private struct SocialFriendsView: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var handle = ""
    var body: some View {
        NavigationStack { List {
            Section("Add by handle") {
                TextField("Friend's handle",text:$handle).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Send request") { Task { await s.friend("request",argument:handle); if s.message == nil { handle = "" } } }
                    .disabled(handle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || s.busy)
            }
            if !s.friends.incoming.isEmpty { Section("Requests for you") {
                ForEach(s.friends.incoming) { u in
                    VStack(alignment:.leading) { row(u)
                        HStack {
                            Button("Accept") { Task { await s.friend("accept",argument:u.id) } }
                            Button("Decline",role:.destructive) { Task { await s.friend("remove",argument:u.id) } }
                        }.buttonStyle(.bordered).disabled(s.busy)
                    }
                }
            } }
            Section("Friends") {
                if s.friends.friends.isEmpty { Text("No friends yet. Send someone a request by handle.").foregroundStyle(.secondary) }
                ForEach(s.friends.friends) { u in row(u).swipeActions { Button("Remove",role:.destructive) { Task { await s.friend("remove",argument:u.id) } } } }
            }
            if !s.friends.outgoing.isEmpty { Section("Sent requests") {
                ForEach(s.friends.outgoing) { u in HStack { row(u); Spacer(); Button("Cancel") { Task { await s.friend("remove",argument:u.id) } }.buttonStyle(.bordered) } }
            } }
        }.navigationTitle("Friends").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
        .modifier(SocialSheetError()) }
    }
    func row(_ u:SocialUser) -> some View {
        VStack(alignment:.leading){ Text(u.displayName).font(.headline); Text("@" + u.handle).font(.caption).foregroundStyle(.secondary) }
    }
}
private struct SocialJoinForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @Binding var code: String
    var body: some View {
        NavigationStack { Form {
            Section("Party invite") {
                TextField("8-character code",text:$code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Preview invite") { Task { await s.inspect(code) } }.disabled(s.busy || SocialInvite.normalize(code) == nil)
            }
            if let invite = s.preview, SocialInvite.normalize(code) == s.pendingCode {
                Section("Before you join") {
                    Text(invite.name).font(.headline)
                    LabeledContent("Host",value:invite.host.displayName)
                    LabeledContent("Members",value:String(invite.memberCount))
                    if let names = invite.memberNames, !names.isEmpty {
                        Text(names.joined(separator:", ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    LabeledContent("Expires",value:Date(timeIntervalSince1970:invite.expiresAt).formatted(date:.omitted,time:.shortened))
                    Text("Members see your profile. People with an invite can preview your display name. Location stays off until you choose to share.").font(.footnote)
                    Button("Join party") { Task { await s.enter(create:false); if s.party != nil { dismiss() } } }.disabled(s.busy)
                }
            }
        }.navigationTitle("Join a party").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } } }
        .task { if SocialInvite.normalize(code) != nil && s.preview == nil { await s.inspect(code) } }
        .modifier(SocialSheetError()) }
    }
}

