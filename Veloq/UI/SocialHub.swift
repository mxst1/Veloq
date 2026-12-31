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
    @State private var showGarage = false
    @State private var showCreate = false
    @State private var showVault = false
    @State private var askLeave = false
    @State private var askShare = false
    @State private var code = ""
    @State private var copiedCode: String?
    private var moving: Bool {
        recorder.current?.automaticCandidate == true || (recorder.current?.state == .recording && (recorder.fresh(Date())?.speed ?? .infinity) > 1.2)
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
            if isMoving {
                showServer = false; showAuth = false; showAccount = false; showFriends = false
                showGarage = false; showCreate = false; showVault = false; showJoin = false; askShare = false
            }
        }
        .onChange(of:social.user?.id) { _, value in if value != nil { showAuth = false; checkLink() } }
        .refreshable { await social.refresh(forceFriends:true) }
        .sheet(isPresented:$showServer) { SocialServerForm() }
        .sheet(isPresented:$showAuth) { SocialAuthForm() }
        .sheet(isPresented:$showAccount) { SocialAccountForm() }
        .sheet(isPresented:$showFriends) { SocialFriendsView() }
        .sheet(isPresented:$showGarage) { SocialGarageView() }
        .sheet(isPresented:$showCreate) { SocialCreateForm() }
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
        } message:{ Text("Everyone in this party, including people who later join using the invite code, can see your latest pin. Fresh fixes from an active drive are sent only while Veloq is open. No route history is shared. Use trusted invites; Apple Maps displays the pins.") }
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
            if social.isolated && !social.hostedFixture {
                Label("Network features are off in this test session.",systemImage:"lock").font(.footnote).accessibilityIdentifier("crew-offline-test")
            } else if social.needsProfile {
                Text("You're signed in. Choose a driver handle and display name to finish setting up Crew.").font(.subheadline).foregroundStyle(p.muted)
                PrimaryAction(title:"Complete your profile",icon:"person.crop.circle.badge.checkmark") { showAuth = true }.disabled(moving)
                Button("Sign out on this iPhone",role:.destructive) { Task { await social.signOut() } }.disabled(social.busy || moving)
            } else if social.hasSession {
                Label("Your saved sign-in is on this iPhone. Reconnect to load your crew.",systemImage:"wifi.slash").font(.footnote)
                Button("Retry connection") { Task { await social.refresh(forceFriends:true) } }.disabled(moving)
                Button("Sign out on this iPhone",role:.destructive) { Task { await social.signOut() } }.disabled(social.busy || moving)
            } else if social.origin != nil || social.hostedFixture {
                if social.managedAuth && !social.hostedSignupEnabled {
                    Label("Invite-only beta",systemImage:"lock.fill").font(.headline)
                    Text("Ask the organizer for access. Your local garage and drive log still work without an account.").font(.footnote).foregroundStyle(p.muted)
                }
                PrimaryAction(title:social.managedAuth && !social.hostedSignupEnabled ? "Sign in" : "Sign in or create account",icon:"person.crop.circle") { showAuth = true }.disabled(moving)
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
            SocialPanel {
                Button { showAccount = true } label:{
                    HStack(spacing:12) {
                        SocialAvatar(user:me)
                        VStack(alignment:.leading,spacing:3) {
                            Text(me.displayName).font(.title2.bold()).lineLimit(1)
                            Text("@" + me.handle).font(.caption).foregroundStyle(p.muted)
                        }
                        Spacer(); Image(systemName:"chevron.right").font(.caption).foregroundStyle(p.muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(moving).accessibilityLabel("My profile")
                Divider()
                HStack(spacing:4) {
                    Button { showFriends = true } label: {
                        VStack(alignment:.leading,spacing:6) {
                            Caption("Friends").foregroundStyle(p.muted)
                            Text("\(social.friends.friends.count)").font(.title2.bold()).monospacedDigit()
                            Text(social.friends.incoming.isEmpty ? "View friends" : "\(social.friends.incoming.count) pending").font(.caption).foregroundStyle(p.accent)
                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(moving).accessibilityLabel("Friends")
                    Divider().frame(height:56)
                    Button { showGarage = true } label: {
                        VStack(alignment:.leading,spacing:6) {
                            Caption("Shared garage").foregroundStyle(p.muted)
                            Image(systemName:"car.2.fill").font(.title2.weight(.semibold))
                            Text("Friends only").font(.caption).foregroundStyle(p.accent)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,12).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(moving).accessibilityLabel("Shared garage")
                }
            }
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
                PrimaryAction(title:"Create party",icon:"person.2.badge.plus") { showCreate = true }.disabled(social.busy || moving)
                Button("Join by code") { showJoin = true }.buttonStyle(.bordered).disabled(social.busy || moving)
            }
        }
        Divider()
        Button { showVault = true } label:{
            HStack { Label("Saved summaries",systemImage:"tray.full"); Spacer(); Image(systemName:"chevron.right").font(.caption) }
        }.buttonStyle(.plain).disabled(moving)
    }
    private func partyCard(_ party: SocialParty) -> some View {
        SocialPanel {
            HStack {
                Caption(isHost ? "Hosting" : "In party"); Spacer()
                Label("\(party.members.count) / 12",systemImage:"person.2.fill").font(.caption.monospacedDigit())
            }.foregroundStyle(p.muted)
            Text(party.name).font(.title2.bold())
            HStack { Image(systemName:"clock"); Text("Expires " + Date(timeIntervalSince1970:party.expiresAt).formatted(date:.omitted,time:.shortened)) }.font(.footnote).foregroundStyle(p.muted)
            Divider()
            let shareStatus = social.sharingRequested ? (social.sharing ? "Your location sharing is on" : "Turning sharing on…") : "Your location sharing is off"
            Label(shareStatus,systemImage:social.sharingRequested ? "location.fill" : "location.slash").font(.headline)
                .accessibilityLabel(shareStatus)
                .accessibilityIdentifier("crew-sharing-status")
            if let note = social.shareNote { Text(note).font(.footnote).foregroundStyle(p.muted) }
            if social.sharingRequested {
                Button("Stop sharing",role:.destructive) { social.stopSharing() }.buttonStyle(.borderedProminent)
            } else {
                Button("Share my live location") { askShare = true }.buttonStyle(.bordered).disabled(moving || !social.sharingCanStart)
            }
            Text("Sharing stops when you close Veloq or finish your drive.").font(.caption).foregroundStyle(p.muted)
            Divider()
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
            Text("Anyone with this code can join before the party expires. Share with people you trust.").font(.caption).foregroundStyle(p.muted)
            Divider()
            SocialPartyMap(party:party,connected:social.connected,viewerID:social.user?.id,localSharing:social.sharing)
            Divider()
            Button(isHost ? "End party" : "Leave party",role:.destructive) { askLeave = true }.font(.footnote).disabled(social.busy)
        }
    }
}

private struct SocialAvatar: View {
    @Environment(\.palette) private var p
    let user: SocialUser
    var body: some View {
        let initial = user.displayName.first.map { String($0).uppercased() } ?? "?"
        Text(initial).font(.title2.weight(.heavy)).foregroundStyle(p.accent)
            .frame(width:48,height:48).background(p.accent.opacity(0.12),in:RoundedRectangle(cornerRadius:12))
            .accessibilityHidden(true)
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
    @Environment(\.palette) private var p
    let party: SocialParty
    let connected: Bool
    let viewerID: String?
    let localSharing: Bool
    var body: some View {
        TimelineView(.periodic(from:.now, by:2)) { time in
            let pins = connected ? party.liveMembers(at:time.date).filter { $0.id != viewerID || localSharing } : []
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Caption("Crew map"); Spacer()
                    Label("\(pins.count) live",systemImage:"location.fill").font(.caption)
                        .foregroundStyle(pins.isEmpty ? p.muted : p.accent)
                }
                if pins.isEmpty {
                    VStack(spacing:9) {
                        Image(systemName:"map").font(.largeTitle).foregroundStyle(p.muted)
                        Text(connected ? "No live pins" : "Map offline").font(.headline)
                        Text(connected ? "Everyone joins privately." : "Waiting for a current update.").font(.caption).foregroundStyle(p.muted)
                    }.frame(maxWidth:.infinity,minHeight:116).background(p.paper,in:RoundedRectangle(cornerRadius:8))
                    .accessibilityElement(children:.combine)
                    .accessibilityIdentifier("crew-map-empty")
                } else {
                    Map(interactionModes:[]) {
                        ForEach(pins) { member in
                            if let loc = member.liveFix(at:time.date) {
                                Marker(member.user.displayName,coordinate:CLLocationCoordinate2D(latitude:loc.lat,longitude:loc.lon))
                            }
                        }
                    }.frame(height:200).clipShape(RoundedRectangle(cornerRadius:8)).accessibilityLabel("Party map, \(pins.count) live pins")
                }
                ForEach(party.members) { m in
                    HStack(spacing:9) {
                        Image(systemName:m.id == party.hostID ? "crown" : "person")
                            .foregroundStyle(p.muted).frame(width:22)
                        VStack(alignment:.leading,spacing:2) {
                            Text(m.user.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(m.id == party.hostID ? "Host" : "Member").font(.caption2).foregroundStyle(p.muted)
                        }
                        Spacer()
                        if let loc = pins.first(where:{$0.id == m.id})?.location {
                            let age = max(0, Int(time.date.timeIntervalSince1970-loc.at))
                            Label("\(age)s ago",systemImage:"location.fill").font(.caption.monospacedDigit()).foregroundStyle(p.accent)
                        } else {
                            Label(!connected ? "Offline" : (m.id == viewerID && !localSharing ? "Off locally" : (m.sharing ? "Waiting for pin" : "Private")),systemImage:"location.slash")
                                .font(.caption).foregroundStyle(p.muted)
                        }
                    }
                }
                Text("Pins are approximate, expire after 30 seconds, and are not for navigation.").font(.caption).foregroundStyle(p.muted)
            }
        }
    }
}

private struct SocialCreateForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        NavigationStack { Form {
            Section("Name your drive") {
                TextField("e.g. Sunday cruise",text:$name).textContentType(.nickname)
                Text("Optional, up to 48 characters.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Private party") {
                Label("Up to 12 members · expires in 2 hours",systemImage:"person.2")
                Label("Invite code required",systemImage:"lock")
                Label("Location is off by default",systemImage:"location.slash")
                Text("Anyone with the code can join and preview member display names. Only members who choose to share are shown on the map.").font(.footnote)
            }
            Section {
                Button("Create private party") { Task { await s.enter(create:true,name:name); if s.party != nil { dismiss() } } }
                    .disabled(s.busy || name.trimmingCharacters(in:.whitespacesAndNewlines).unicodeScalars.count > 48)
            }
        }.navigationTitle("New group drive").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
        .modifier(SocialSheetError()) }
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
    @State private var email = ""
    @State private var handle = ""
    @State private var name = ""
    @State private var password = ""
    @State private var deleting = false
    @State private var deletePassword = ""
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack { Form {
            if s.managedAuth && s.needsProfile { setupFields }
            else if s.managedAuth && s.hasSession && s.user == nil {
                Section { Text("Your sign-in is saved. Reconnect to Crew before choosing a profile.").font(.footnote)
                    Button("Retry connection") { Task { await s.refresh(forceFriends:true); if s.user != nil { dismiss() } } }.disabled(s.busy)
                    Button("Sign out",role:.destructive) { Task { await s.signOut(); if !s.hasSession { dismiss() } } }.disabled(s.busy)
                }
            } else { credentialFields }
            Text(s.origin?.absoluteString ?? "").font(.caption).foregroundStyle(.secondary)
        }.navigationTitle(s.needsProfile ? "Set up your profile" : "Driver account").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Close") { dismiss() } } }
        .confirmationDialog("Permanently delete your account?",isPresented:$confirmDelete,titleVisibility:.visible) {
            Button("Delete account",role:.destructive) {
                let reviewed = deletePassword; deletePassword = ""
                Task { await s.deleteAccount(password:reviewed); if !s.hasSession { dismiss() } }
            }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("This deletes your server account, not the drives on this iPhone.") }
        .modifier(SocialSheetError()) }
    }
    private var handleValid: Bool {
        let clean = handle.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return (3...24).contains(clean.utf8.count) && clean.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }
    private var nameValid: Bool {
        let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
        return !clean.isEmpty && clean.unicodeScalars.count <= 40
    }
    private var credentialFields: some View {
        Group {
            if !s.managedAuth || s.hostedSignupEnabled {
                Picker("Account",selection:$registering) { Text("Sign in").tag(false); Text("Create account").tag(true) }.pickerStyle(.segmented)
            } else {
                Section("Invite-only beta") {
                    Text("Ask the organizer for access. Sign in using your provisioned account.").font(.footnote)
                        .accessibilityIdentifier("crew-invite-only-note")
                }
            }
            Section("Your account") {
                if s.managedAuth {
                    TextField("Email",text:$email).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress).textContentType(.emailAddress)
                        .accessibilityIdentifier("crew-auth-email")
                } else {
                    TextField("Handle",text:$handle).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    if registering { TextField("Display name",text:$name).textContentType(.nickname) }
                }
                SecureField("Password",text:$password).textContentType(registering ? .newPassword : .password)
                if registering {
                    Text(s.managedAuth ? "Use a unique password of 12 characters or more. Confirm your email before choosing a driver profile." : "Handle: 3-24 letters, digits or underscores. Password: 12-128 characters.").font(.footnote)
                }
            }
            if let note = s.authNote { Section { Label(note,systemImage:"envelope.badge").font(.footnote) } }
            Section {
                Button(registering ? "Create account" : "Sign in") {
                    Task {
                        if s.managedAuth {
                            await s.managedSignIn(email:email,password:password,register:registering)
                            password = ""
                            if s.authNote != nil { registering = false }
                        } else {
                            await s.signIn(handle:handle,password:password,displayName:registering ? name : nil)
                            if s.user != nil { password = "" }
                        }
                        if s.user != nil { dismiss() }
                    }
                }.disabled(s.busy || password.isEmpty || (s.managedAuth ? !email.contains("@") : handle.isEmpty) || (registering && (password.count < 12 || (!s.managedAuth && !nameValid))))
            }
            if s.managedAuth {
                Section { Text("Your email is for authentication only. Friends see your chosen handle and display name, not your email. Joining a group drive never turns on location sharing. Your local garage and drive log work without an account.").font(.footnote) }
            }
        }
    }
    private var setupFields: some View {
        Group {
            Section("Choose a driver identity") {
                TextField("Handle",text:$handle).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    .accessibilityIdentifier("crew-profile-handle")
                TextField("Display name",text:$name).textContentType(.nickname)
                Text("Handle: 3–24 letters, digits or underscores. Your display name can be up to 40 characters. Both are visible to friends and people in your private party.").font(.footnote)
                Button("Create profile") { Task { await s.setupProfile(handle:handle,displayName:name); if s.user != nil { dismiss() } } }
                    .disabled(s.busy || !handleValid || !nameValid)
            }
            Section {
                Text("Your garage cards and live location are private until you explicitly choose to share them.").font(.footnote)
                Button("Sign out",role:.destructive) { Task { await s.signOut(); if !s.hasSession { dismiss() } } }.disabled(s.busy)
                if deleting {
                    SecureField("Confirm password",text:$deletePassword).textContentType(.password)
                    Button("Delete account",role:.destructive) { confirmDelete = true }.disabled(s.busy || deletePassword.isEmpty)
                } else { Button("Delete account…",role:.destructive) { deleting = true }.disabled(s.busy) }
            }
        }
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
            } header:{ Text("Account") } footer:{ Text("Server account deletion removes its profile, friendships, memberships, shared vehicle cards and saved summaries. Your local logbook stays on this iPhone.") }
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
                ForEach(s.friends.friends) { u in
                    NavigationLink { SocialFriendProfileView(friend:u) } label:{ row(u) }
                    .accessibilityIdentifier("crew-friend-\(u.handle)")
                    .swipeActions { Button("Remove",role:.destructive) { Task { await s.friend("remove",argument:u.id) } } }
                }
            }
            if !s.friends.outgoing.isEmpty { Section("Sent requests") {
                ForEach(s.friends.outgoing) { u in HStack { row(u); Spacer(); Button("Cancel") { Task { await s.friend("remove",argument:u.id) } }.buttonStyle(.bordered) } }
            } }
        }.navigationTitle("Friends").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
        .modifier(SocialSheetError()) }
    }
    func row(_ u:SocialUser) -> some View {
        HStack(spacing:10) {
            SocialAvatar(user:u)
            VStack(alignment:.leading){ Text(u.displayName).font(.headline); Text("@" + u.handle).font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical,3)
    }
}

private struct SocialGarageCardRow: View {
    let card: SocialGarageVehicle
    @Environment(\.palette) private var p
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:"car.side.fill").font(.title2).foregroundStyle(p.accent)
                .frame(width:48,height:44).background(p.accent.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
            VStack(alignment:.leading,spacing:3) {
                Text(card.label).font(.headline)
                if !card.detail.isEmpty && card.detail != card.label { Text(card.detail).font(.caption).foregroundStyle(p.muted) }
            }
        }.padding(.vertical,4)
    }
}

private struct SocialFriendProfileView: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.palette) private var p
    @Environment(\.scenePhase) private var phase
    @State private var profile: SocialFriendProfile?
    @State private var loaded = false
    @State private var askRemove = false
    @Environment(\.dismiss) private var dismiss
    let friend: SocialUser
    private var stillFriend: Bool { s.friends.friends.contains { $0.id == friend.id } }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                if let profile, stillFriend, phase == .active, s.hasSession {
                    SocialPanel {
                        HStack(spacing:12) {
                            SocialAvatar(user:profile.user)
                            VStack(alignment:.leading) {
                                Text(profile.user.displayName).font(.title2.bold())
                                Text("@"+profile.user.handle).font(.subheadline).foregroundStyle(p.muted)
                            }
                            Spacer()
                        }
                        Label("Friends",systemImage:"checkmark.seal.fill").font(.caption).foregroundStyle(p.accent)
                    }
                    SocialPanel {
                        Caption("Shared garage").foregroundStyle(p.muted)
                        if profile.garage.isEmpty { Text("No vehicle cards shared.").font(.subheadline).foregroundStyle(p.muted) }
                        ForEach(profile.garage) { card in SocialGarageCardRow(card:card) }
                        Text("Only vehicle cards chosen for friends appear here. Drive history and location are private.").font(.caption).foregroundStyle(p.muted)
                    }
                } else if !loaded && stillFriend && phase == .active {
                    ProgressView("Loading profile…").frame(maxWidth:.infinity)
                } else {
                    ContentUnavailableView("Profile unavailable",systemImage:"lock",description:Text("The profile may be offline or no longer shared with you."))
                }
                if stillFriend {
                    Button("Remove friend",role:.destructive) { askRemove = true }.font(.footnote).disabled(s.busy)
                }
            }.padding(18)
        }.background(p.paper).navigationTitle("Driver profile").navigationBarTitleDisplayMode(.inline)
        .task(id:phase) {
            guard phase == .active else { profile = nil; return }
            loaded = false
            while !Task.isCancelled && stillFriend && s.hasSession {
                let fresh = await s.friendProfile(friend.id)
                guard !Task.isCancelled else { return }
                profile = fresh; loaded = true
                do { try await Task.sleep(nanoseconds:10_000_000_000) } catch { return }
            }
            profile = nil
        }
        .onDisappear { profile = nil }
        .onChange(of:stillFriend) { _, value in if !value { profile = nil } }
        .onChange(of:s.hasSession) { _, value in if !value { profile = nil } }
        .confirmationDialog("Remove \(friend.displayName) from your friends?",isPresented:$askRemove,titleVisibility:.visible) {
            Button("Remove friend",role:.destructive) { Task { await s.friend("remove",argument:friend.id); if !stillFriend { dismiss() } } }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("You will lose access to each other's shared garage cards. Existing private group drives are separate.") }
        .modifier(SocialSheetError())
    }
}

struct SocialGarageView: View {
    @EnvironmentObject private var s: SocialStore
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var removing: SocialGarageVehicle?
    private func shared(_ car: Vehicle) -> SocialGarageVehicle? {
        s.sharedGarage.first { $0.id == car.id.uuidString.lowercased() }
    }
    private var remoteOnly: [SocialGarageVehicle] {
        let localIDs = Set(recorder.garage.map { $0.id.uuidString.lowercased() })
        return s.sharedGarage.filter { !localIDs.contains($0.id) }
    }
    var body: some View {
        NavigationStack { List {
            Section {
                Label("Private by default",systemImage:"lock.fill").font(.headline)
                Text("Publish vehicle cards only for accepted friends. Nothing is taken from your garage automatically. Photos, specifications, drive history and routes stay on this iPhone.").font(.footnote)
            }
            if s.garageLoaded, let owner = s.user?.id {
                Section("Vehicles on this iPhone") {
                    if recorder.garage.isEmpty { Text("Add a vehicle in the Garage tab first.").foregroundStyle(.secondary) }
                    ForEach(recorder.garage) { car in
                        let published = shared(car)
                        NavigationLink {
                            SocialGaragePublishForm(card:published ?? SocialGarageVehicle(vehicle:car),owner:owner,existing:published != nil)
                        } label: {
                            VStack(alignment:.leading,spacing:4) {
                                SocialGarageCardRow(card:published ?? SocialGarageVehicle(vehicle:car))
                                Label(published == nil ? "Private · choose details to publish" : "Visible to friends · edit card",systemImage:published == nil ? "lock" : "person.2.fill")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.accessibilityIdentifier("crew-garage-\(car.name)")
                        .accessibilityValue(published == nil ? "Private" : "Visible to friends")
                        .swipeActions {
                            if let published { Button("Unpublish",role:.destructive) { removing = published } }
                        }
                    }
                }
                if !remoteOnly.isEmpty {
                    Section {
                        ForEach(remoteOnly) { card in
                            HStack { SocialGarageCardRow(card:card); Spacer()
                                Button("Unpublish",role:.destructive) { removing = card }.buttonStyle(.bordered).disabled(s.busy)
                            }
                        }
                    } header:{ Text("Other published cards") } footer:{ Text("These cards are still visible to friends even though their local vehicle is not on this iPhone. Unpublish to remove them.") }
                }
                Section { Text("\(s.sharedGarage.count) of 25 cards published").font(.caption).foregroundStyle(.secondary) }
            } else {
                Section {
                    if s.busy { ProgressView("Loading shared cards…") }
                    else { Button("Load shared garage") { Task { await s.loadGarage() } } }
                    Text("Connect to the server to check which cards are currently published before making changes.").font(.footnote)
                }
            }
        }.navigationTitle("Shared garage").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Done") { dismiss() } } }
        .task(id:phase) { if phase == .active { await s.loadGarage() } }
        .refreshable { await s.loadGarage() }
        .confirmationDialog("Remove this card from your friends' view?",isPresented:Binding(get:{removing != nil},set:{if !$0 { removing = nil }}),titleVisibility:.visible) {
            Button("Unpublish vehicle",role:.destructive) {
                if let card = removing, let owner = s.user?.id { Task { await s.unpublishVehicle(card,owner:owner) } }
                removing = nil
            }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("The local vehicle and its drives will not be removed.") }
        .modifier(SocialSheetError()) }
    }
}

private struct SocialGaragePublishForm: View {
    @EnvironmentObject private var s: SocialStore
    @Environment(\.dismiss) private var dismiss
    let card: SocialGarageVehicle
    let owner: String
    let existing: Bool
    @State private var label: String
    @State private var make: String
    @State private var model: String
    @State private var askPublish = false
    @State private var askUnpublish = false
    init(card: SocialGarageVehicle, owner: String, existing: Bool) {
        self.card = card; self.owner = owner; self.existing = existing
        _label = State(initialValue:card.label); _make = State(initialValue:card.make); _model = State(initialValue:card.model)
    }
    private var draft: SocialGarageVehicle { SocialGarageVehicle(id:card.id,label:label,make:make,model:model) }
    var body: some View {
        Form {
            Section("Friends-visible fields") {
                TextField("Display label",text:$label).accessibilityIdentifier("crew-garage-label")
                TextField("Make (optional)",text:$make)
                TextField("Model (optional)",text:$model)
                Text("Each field can be up to 60 characters. Do not include your plate, VIN, address or other identifying details.").font(.footnote)
            }
            Section("Card preview") { SocialGarageCardRow(card:draft) }
            Section {
                Text("Only these three text fields, and an opaque vehicle ID, will be sent to your chosen crew server. All current and future accepted friends can see this card until you unpublish it.").font(.footnote)
                Button(existing ? "Update shared card" : "Review and publish") { askPublish = true }
                    .disabled(s.busy || !s.garageLoaded || !draft.valid || (!existing && s.sharedGarage.count >= 25))
                if existing {
                    Button("Unpublish vehicle",role:.destructive) { askUnpublish = true }.disabled(s.busy || !s.garageLoaded)
                }
            }
        }.navigationTitle(existing ? "Edit shared vehicle" : "Publish vehicle").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(existing ? "Update this card for all friends?" : "Publish this card to your friends?",isPresented:$askPublish,titleVisibility:.visible) {
            Button(existing ? "Update for friends" : "Publish to friends") {
                let reviewed = draft
                Task { if await s.publishVehicle(reviewed,owner:owner) { dismiss() } }
            }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("\(draft.label)\n\(draft.detail)\nPhotos, specifications and drives are not included.") }
        .confirmationDialog("Unpublish this vehicle card?",isPresented:$askUnpublish,titleVisibility:.visible) {
            Button("Remove shared card",role:.destructive) { Task { if await s.unpublishVehicle(card,owner:owner) { dismiss() } } }
            Button("Cancel",role:.cancel) {}
        } message:{ Text("Your local vehicle and drives stay on this iPhone.") }
        .modifier(SocialSheetError())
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

