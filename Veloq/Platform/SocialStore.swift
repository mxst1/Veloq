import SwiftUI
import Foundation

/// The token stays in the Keychain and is scoped to a single explicit server origin. Live consent is never persisted.
@MainActor final class SocialStore: ObservableObject {
    @Published private(set) var origin: URL?
    @Published private(set) var user: SocialUser?
    @Published private(set) var friends = SocialFriends()
    @Published private(set) var party: SocialParty?
    @Published private(set) var preview: SocialPreview?
    @Published private(set) var pendingCode = ""
    @Published private(set) var busy = false
    @Published private(set) var sharing = false
    @Published private(set) var connected = false
    @Published private(set) var hasSession = false
    @Published private(set) var needsProfile = false
    @Published private(set) var authNote: String?
    @Published var message: String?
    @Published private(set) var lastSync: Date?
    @Published private(set) var summaries: [String:SocialSummary] = [:]
    @Published private(set) var vaultLoaded = false
    @Published private(set) var shareNote: String?
    @Published private(set) var sharedGarage: [SocialGarageVehicle] = []
    @Published private(set) var garageLoaded = false
    let isolated: Bool
    let fixture: Bool
    let hostedFixture: Bool
    let hostedSignupEnabled: Bool
    private let configured: URL?
    private let storeKey = "social.origin.v1"
    private var api: SocialTransport?
    private var token: String?
    private var foreground = false
    private var visible = false
    private var busySync = false
    private var loadAttempted = false
    private var stateRevision = 0
    private var consentID = 0
    private var pendingEnable: String?
    private var pendingStop: String?
    private var shareSince: Date?
    private var driveID: UUID?
    private var lastPublished: Double?
    private var isPublishing = false
    private var refreshingFriendsAt = Date.distantPast
    #if DEBUG && targetEnvironment(simulator)
    static let localHTTP = true
    #else
    static let localHTTP = false
    #endif

    init() {
        let args = ProcessInfo.processInfo.arguments
        let isTest = args.contains("-ui-isolated") || args.contains("-ui-replay")
        isolated = isTest
        let declaredSignup = (Bundle.main.object(forInfoDictionaryKey:"VeloqHostedSignupEnabled") as? String)?.uppercased() == "YES"
        #if DEBUG
        fixture = args.contains("-ui-isolated") && args.contains("-ui-crew-fixture") && !args.contains("-ui-replay")
        let fixtureHosted = args.contains("-ui-isolated") && args.contains("-ui-hosted-auth-fixture") && !args.contains("-ui-replay")
        hostedFixture = fixtureHosted
        hostedSignupEnabled = isTest ? (fixtureHosted && args.contains("-ui-hosted-signup-fixture")) : declaredSignup
        #else
        fixture = false
        hostedFixture = false
        hostedSignupEnabled = declaredSignup
        #endif
        let hosted = SocialHostedConfig(url:Bundle.main.object(forInfoDictionaryKey:"VeloqSupabaseURL") as? String ?? "",
            key:Bundle.main.object(forInfoDictionaryKey:"VeloqSupabasePublishableKey") as? String ?? "")
        let declared = Bundle.main.object(forInfoDictionaryKey: "VeloqServiceURL") as? String
        let baked = declared.flatMap { SocialEndpoint.origin($0, allowLocalHTTP: Self.localHTTP) }
        let configuredOrigin = hosted?.origin ?? baked
        configured = configuredOrigin
        let chosen = isTest ? nil : configuredOrigin ?? UserDefaults.standard.string(forKey: storeKey).flatMap { SocialEndpoint.origin($0, allowLocalHTTP: Self.localHTTP) }
        origin = chosen
        api = chosen.map { SocialTransport($0,hosted:hosted) }
        #if DEBUG
        if fixture {
            // Network-isolated preview of a signed-in crew. No keychain,
            // account or location mutations are permitted in this fixture.
            let me = SocialUser(id:"fixture-driver",handle:"driver",displayName:"Alex")
            let friend = SocialUser(id:"fixture-friend",handle:"jordan",displayName:"Jordan")
            let incoming = SocialUser(id:"fixture-request",handle:"sam",displayName:"Sam")
            user = me; hasSession = true; connected = true
            friends = SocialFriends(friends:[friend], incoming:[incoming])
            party = SocialParty(id:"fixture-party",name:"Sunday cruise",code:"AB12CD34",hostID:me.id,
                expiresAt:Date().addingTimeInterval(3600).timeIntervalSince1970,
                members:[SocialMember(user:me,sharing:false,location:nil),SocialMember(user:friend,sharing:false,location:nil)])
            lastSync = Date()
        }
        if hostedFixture && args.contains("-ui-hosted-profile-fixture") {
            hasSession = true; needsProfile = true; connected = true
        }
        #endif
    }
    var managedAuth: Bool { api?.managedAuth == true || hostedFixture }
    var sharingRequested: Bool { sharing || pendingEnable != nil }
    var sharingCanStart: Bool { !busy && pendingStop == nil && !sharingRequested }
    var canChangeServer: Bool { configured == nil && !hasSession && user == nil && !isolated }
    func setServer(_ raw: String) {
        guard canChangeServer, !busy,
              let url = SocialEndpoint.origin(raw, allowLocalHTTP: Self.localHTTP) else {
            message = "Enter a trusted HTTPS server address with no path, query, or sign-in details."; return
        }
        origin = url; api = SocialTransport(url); loadAttempted = false
        UserDefaults.standard.set(url.absoluteString, forKey: storeKey)
        clearSession(); loadAttempted = false
        Task { await refresh() }
    }
    func receiveInvite(_ code: String) {
        guard let normalized = SocialInvite.normalize(code) else { return }
        pendingCode = normalized; preview = nil; stateRevision += 1
    }
    func visible(_ isVisible: Bool) {
        visible = isVisible
        if isVisible { Task { await refresh() } }
    }
    func appIsActive(_ value: Bool) {
        foreground = value
        if !value { stopSharing() }
        else if visible { Task { await refresh() } }
    }
    func recordingChanged(_ state: DriveState?, id: UUID?) {
        guard sharing || pendingEnable != nil else { return }
        if state == .recording, let id {
            if let driveID, driveID != id { stopSharing() } else { driveID = id }
        } else if driveID != nil { stopSharing() }
    }
    private func clearSession() {
        token = nil; hasSession = false; user = nil; needsProfile = false; authNote = nil
        friends = .init(); party = nil; preview = nil
        connected = false; sharing = false; shareNote = nil; pendingEnable = nil; pendingStop = nil; driveID = nil
        shareSince = nil; lastPublished = nil; lastSync = nil
        summaries = [:]; vaultLoaded = false
        sharedGarage = []; garageLoaded = false
        refreshingFriendsAt = .distantPast; consentID += 1; stateRevision += 1
    }
    private func clearParty() {
        sharing = false; party = nil; shareSince = nil; lastPublished = nil; driveID = nil; shareNote = nil
        pendingEnable = nil; pendingStop = nil; consentID += 1
    }
    private func restoreIfNeeded() {
        guard !loadAttempted, !isolated, let origin, let api else { return }
        do {
            if api.managedAuth { token = try api.restoreManagedSession() }
            else { token = try SocialKeychain.read(origin) }
            hasSession = token != nil; loadAttempted = true
        } catch { message = error.localizedDescription }
    }
    private func fail(_ error: Error, token used: String? = nil) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if case let SocialError.http(s, _) = error, s == 401, let used, token == used {
            if api?.managedAuth == true { try? api?.forgetManagedSession() }
            else if let origin { try? SocialKeychain.delete(origin) }
            clearSession(); loadAttempted = true
        }
        message = error.localizedDescription
    }
    func signIn(handle: String, password: String, displayName: String?) async {
        guard !isolated, !busy, let api, !api.managedAuth, let origin else { return }
        busy = true; defer { busy = false }
        let h = handle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var json = ["handle":h, "password":password]
        let path = displayName == nil ? "login" : "register"
        if let displayName { json["displayName"] = displayName.trimmingCharacters(in: .whitespacesAndNewlines) }
        do {
            let auth: SocialAuth = try await api.request("POST", [path], json: json)
            do { try SocialKeychain.write(auth.token, at: origin) }
            catch {
                let _: SocialAck? = try? await api.request("DELETE", ["session"], token: auth.token)
                throw error
            }
            token = auth.token; user = auth.user; hasSession = true; connected = true
            loadAttempted = true; stateRevision += 1
            await refresh(forceFriends: true)
        } catch { fail(error) }
    }
    func managedSignIn(email: String,password: String,register: Bool) async {
        guard !isolated, !busy, !hasSession, let api, api.managedAuth,
              !register || hostedSignupEnabled else { return }
        busy = true; defer { busy = false }
        authNote = nil
        do {
            guard let identity = try await api.managedSignIn(email:email,password:password,register:register) else {
                authNote = "Check your email for a confirmation link. After confirming, return to Veloq and sign in. If you already have an account, sign in instead."
                return
            }
            token = identity; hasSession = true; loadAttempted = true; stateRevision += 1
            await fetchManagedProfile(api:api,identity:identity)
        } catch { fail(error) }
    }
    private func fetchManagedProfile(api: SocialTransport,identity: String) async {
        do {
            let me: SocialUser = try await api.request("GET",["me"],token:identity)
            guard token == identity else { return }
            user = me; needsProfile = false; connected = true; stateRevision += 1
            await refresh(forceFriends:true)
        } catch SocialError.http(404, _) {
            guard token == identity else { return }
            needsProfile = true; connected = true; authNote = nil
        } catch { fail(error,token:identity) }
    }
    func setupProfile(handle: String,displayName: String) async {
        guard !busy, needsProfile, managedAuth, let api, let identity = token else { return }
        let cleanHandle = handle.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let cleanName = displayName.trimmingCharacters(in:.whitespacesAndNewlines)
        busy = true; defer { busy = false }
        do {
            let me: SocialUser = try await api.request("POST",["profile"],token:identity,json:["handle":cleanHandle,"displayName":cleanName])
            guard token == identity else { return }
            user = me; needsProfile = false; connected = true; stateRevision += 1
            await refresh(forceFriends:true)
        } catch { fail(error,token:identity) }
    }
    /// On an offline sign-out, forget the bearer locally regardless. The UI reports if remote revocation failed.
    func signOut() async {
        guard !busy, let api, let origin else { return }
        busy = true; defer { busy = false }
        let old = token
        stopSharing()
        if api.managedAuth {
            do {
                try await api.managedSignOut {
                    clearSession(); pendingCode = ""; loadAttempted = true
                }
            } catch {
                if hasSession { fail(error); return }
                message = "Signed out on this iPhone. Server sign-out couldn't be confirmed. The last shared pin expires automatically."
            }
            return
        }
        do { try SocialKeychain.delete(origin) } catch { fail(error); return }
        clearSession(); pendingCode = ""; loadAttempted = true
        guard let old else { return }
        do { let _: SocialAck = try await api.request("DELETE", ["session"], token: old) }
        catch {
            if case let SocialError.http(s, _) = error, s == 401 { return }
            message = "Signed out on this iPhone. Server sign-out couldn't be confirmed. Live sharing has stopped on this phone."
        }
    }
    func deleteAccount(password: String) async {
        guard !busy, let api, let token, let origin else { return }
        busy = true; defer { busy = false }; stopSharing()
        do {
            if api.managedAuth { try await api.managedDeleteAccount(identity:token,password:password) }
            else { let _: SocialAck = try await api.request("DELETE",["me"],token:token,json:["password":password]) }
            clearSession(); loadAttempted = true; pendingCode = ""
            if api.managedAuth { try api.forgetManagedSession() }
            else { try SocialKeychain.delete(origin) }
            message = "Account deleted. Drives stored on this iPhone were not removed."
        } catch { fail(error) }
    }
    func profile(_ name: String) async {
        guard !busy, let api, let token else { return }
        busy = true; defer { busy = false }
        do {
            let updated: SocialUser = try await api.request("PATCH", ["me"], token: token, json: ["displayName":name.trimmingCharacters(in: .whitespacesAndNewlines)])
            user = updated; stateRevision += 1
        } catch { fail(error, token: token) }
    }
    func friend(_ action: String, argument: String) async {
        guard !busy, let api, let token else { return }
        busy = true; defer { busy = false }
        do {
            switch action {
            case "request": let _: SocialAck = try await api.request("POST", ["friends","request"], token: token, json: ["handle":argument.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)])
            case "accept": let _: SocialAck = try await api.request("POST", ["friends","accept"], token: token, json: ["id":argument])
            case "remove": let _: SocialAck = try await api.request("DELETE", ["friends",argument], token: token)
            default: return
            }
            stateRevision += 1
            friends = try await api.request("GET", ["friends"], token: token)
            refreshingFriendsAt = Date()
        } catch { fail(error, token: token) }
    }
    func inspect(_ value: String) async {
        guard !busy, let api, let token else { return }
        guard let code = SocialInvite.normalize(value) else { message = "A party code has eight letters or numbers."; return }
        receiveInvite(code); let guardRevision = stateRevision
        busy = true; defer { busy = false }
        do {
            let found: SocialPreview = try await api.request("GET", ["parties","preview",code], token: token)
            if guardRevision == stateRevision { preview = found }
        } catch { fail(error, token: token) }
    }
    func enter(create: Bool, name: String = "") async {
        guard !busy, let api, let token, party == nil else { return }
        if !create && (preview == nil || SocialInvite.normalize(pendingCode) == nil) { return }
        busy = true; defer { busy = false }
        do {
            let next: SocialParty
            if create {
                let clean = name.trimmingCharacters(in:.whitespacesAndNewlines)
                if clean.unicodeScalars.count > 48 { throw SocialError.http(400,"Party names must be 48 characters or fewer.") }
                next = try await api.request("POST", ["parties"], token: token, json: clean.isEmpty ? [:] : ["name":clean])
            }
            else { next = try await api.request("POST", ["parties","join"], token: token, json: ["code":pendingCode]) }
            clearParty(); party = next; pendingCode = ""; preview = nil; connected = true; stateRevision += 1
        } catch { fail(error, token: token) }
    }
    /// Only server-published vehicle cards, retrieved when this account opens their shared garage.
    func loadGarage() async {
        #if DEBUG
        if fixture { garageLoaded = true; return }
        #endif
        guard !isolated, !busy, let api, let token, user != nil else { return }
        busy = true; defer { busy = false }
        garageLoaded = false
        do {
            let result: SocialGarage = try await api.request("GET",["me","garage"],token:token)
            guard self.token == token else { return }
            sharedGarage = result.vehicles; garageLoaded = true
        } catch { fail(error,token:token) }
    }
    /// A friend profile is fetched on demand, never persisted or returned for a pending request.
    func friendProfile(_ id: String) async -> SocialFriendProfile? {
        #if DEBUG
        if fixture, let friend = friends.friends.first(where: { $0.id == id }) {
            return SocialFriendProfile(user:friend,garage:[SocialGarageVehicle(id:"11111111-1111-4111-8111-111111111111",label:"Weekend roadster",make:"Mazda",model:"MX-5")])
        }
        #endif
        guard !isolated, foreground, let api, let token, friends.friends.contains(where:{$0.id == id}) else { return nil }
        do {
            let profile: SocialFriendProfile = try await api.request("GET",["friends",id,"profile"],token:token)
            guard self.token == token, foreground, !Task.isCancelled,
                  profile.user.id == id, friends.friends.contains(where:{$0.id == id}) else { return nil }
            return profile
        } catch {
            if case let SocialError.http(status, _) = error, status == 401 { fail(error, token:token) }
            return nil
        }
    }
    @discardableResult func publishVehicle(_ card: SocialGarageVehicle, owner: String) async -> Bool {
        guard !isolated, !busy, foreground, garageLoaded, card.valid, user?.id == owner, let api, let token else { return false }
        busy = true; defer { busy = false }
        do {
            let saved: SocialGarageVehicle = try await api.request("PUT",["me","garage",card.id],token:token,json:card.publishFields)
            guard self.token == token, user?.id == owner, saved.id == card.id else { return false }
            sharedGarage.removeAll { $0.id == saved.id }
            sharedGarage.append(saved); return true
        } catch {
            // The response could be lost after a mutation. Refresh rather than guessing publication state.
            garageLoaded = false; fail(error,token:token); return false
        }
    }
    @discardableResult func unpublishVehicle(_ card: SocialGarageVehicle, owner: String) async -> Bool {
        guard !isolated, !busy, foreground, garageLoaded, user?.id == owner, let api, let token else { return false }
        busy = true; defer { busy = false }
        do {
            let _: SocialAck = try await api.request("DELETE",["me","garage",card.id],token:token)
            guard self.token == token, user?.id == owner else { return false }
            sharedGarage.removeAll { $0.id == card.id }; return true
        } catch { garageLoaded = false; fail(error,token:token); return false }
    }
    /// Fetches only this account's summary records, never reads the local route database.
    func loadVault() async {
        guard !busy, let api, let token, user != nil else { return }
        busy = true; defer { busy = false }
        var collected = [String:SocialSummary](), cursor = 0
        do {
            for _ in 0...100 {
                let page: SocialSummaryPage = try await api.request("GET", ["summaries"], token:token, after:cursor)
                for item in page.items { collected[item.id.lowercased()] = item }
                if !page.more {
                    guard self.token == token else { return }
                    summaries = collected; vaultLoaded = true; return
                }
                guard page.next > cursor else { throw SocialError.invalidResponse }
                cursor = page.next
            }
            throw SocialError.invalidResponse
        } catch { fail(error,token:token) }
    }
    func saveSummary(_ drive: Drive, expectedRevision: Int, owner: String) async {
        guard !busy, vaultLoaded, user?.id == owner, drive.state == .finished, let api, let token else { return }
        busy = true; defer { busy = false }
        let key = drive.id.uuidString.lowercased()
        do {
            let updated: SocialSummary = try await api.request("PUT", ["summaries",key], token:token,
                json:["baseRevision":expectedRevision, "startedAt":drive.started.timeIntervalSince1970,
                      "durationS":drive.seconds, "distanceM":drive.distance])
            guard self.token == token else { return }
            summaries[key] = updated
        } catch { vaultFailure(error,token:token) }
    }
    func eraseSummary(_ item: SocialSummary, owner: String) async {
        guard !busy, user?.id == owner, let api, let token else { return }
        busy = true; defer { busy = false }
        do {
            let gone: SocialSummary = try await api.request("DELETE", ["summaries",item.id], token:token, json:["baseRevision":item.revision])
            guard self.token == token else { return }
            summaries[item.id.lowercased()] = gone
        } catch { vaultFailure(error,token:token) }
    }
    private func vaultFailure(_ error: Error, token: String) {
        if case let SocialError.http(status, detail) = error, status == 409 {
            vaultLoaded = false; message = detail + " Refresh the server list before making another change."
        } else { fail(error,token:token) }
    }
    func accountExport() async -> Data? {
        guard !busy, let api, let token else { return nil }
        busy = true; defer { busy = false }
        do {
            let archive: SocialArchive = try await api.request("GET", ["me","export"], token:token)
            guard self.token == token else { return nil }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
            return try encoder.encode(archive)
        } catch { fail(error,token:token); return nil }
    }
    func leave() async {
        guard !busy, let p = party, let api, let token else { return }
        stopSharing(); busy = true; defer { busy = false }
        do {
            let _: SocialAck = try await api.request("DELETE", ["parties",p.id,"membership"], token: token)
            clearParty(); stateRevision += 1
        } catch {
            if case let SocialError.http(s, _) = error, s == 404 { clearParty(); stateRevision += 1 }
            else { fail(error, token: token) }
        }
    }
    func startSharing(for activeDrive: UUID?) async {
        guard sharingCanStart, !isolated, foreground, let p = party, let api, let token,
              p.expiresAt > Date().timeIntervalSince1970 else { return }
        busy = true; defer { busy = false }; consentID += 1
        let lease = consentID
        pendingEnable = p.id; driveID = activeDrive
        do {
            let _: SocialAck = try await api.request("PUT", ["parties",p.id,"sharing"], token: token, json:["enabled":true])
            guard foreground, consentID == lease, party?.id == p.id, self.token == token else {
                let _: SocialAck? = try? await api.request("PUT", ["parties",p.id,"sharing"], token: token, json:["enabled":false]); return
            }
            pendingEnable = nil; pendingStop = nil; sharing = true; shareSince = Date()
            shareNote = "Waiting for a fresh fix from your active drive."; stateRevision += 1
        } catch {
            pendingEnable = nil; pendingStop = p.id; driveID = nil; shareNote = "Sharing is off on this iPhone."; fail(error, token: token)
        }
    }
    func stopSharing() {
        guard sharing || pendingEnable != nil else { return }
        let id = pendingEnable ?? party?.id
        consentID += 1; sharing = false; shareSince = nil; driveID = nil; lastPublished = nil
        pendingEnable = nil; pendingStop = id; stateRevision += 1
        shareNote = "Sharing stopped on this iPhone."
        let lease = consentID
        guard let id, let api, let token else { return }
        Task {
            do {
                let _: SocialAck = try await api.request("PUT", ["parties",id,"sharing"], token:token, json:["enabled":false])
                if consentID == lease { pendingStop = nil; shareNote = "Location removed from the party map." }
            } catch {
                if consentID == lease {
                    shareNote = "Stopped on this iPhone. Server removal isn't confirmed; the last pin expires automatically."
                }
            }
        }
    }
    internal func refresh(forceFriends: Bool = false) async {
        guard !isolated, visible || sharing, foreground, let api else { return }
        restoreIfNeeded()
        guard let token, !busySync else { return }
        if needsProfile { return }
        busySync = true; defer { busySync = false }
        let rev = stateRevision
        do {
            let me: SocialUser
            if let user { me = user } else { me = try await api.request("GET", ["me"], token:token) }
            let state: SocialCurrent = try await api.request("GET", ["parties","current"], token:token)
            let loadFriends = visible && (forceFriends || Date().timeIntervalSince(refreshingFriendsAt) > 20)
            var list: SocialFriends?
            if loadFriends { list = try await api.request("GET", ["friends"], token:token) }
            guard rev == stateRevision, self.token == token, foreground else { return }
            user = me
            if state.party?.id != party?.id { clearParty() }
            party = state.party
            if let list { friends = list; refreshingFriendsAt = Date() }
            connected = true; lastSync = Date()
            if let remote = party?.members.first(where: {$0.id == me.id}), sharing && !remote.sharing {
                stopSharing()
            }
            if let pendingStop, !sharing, pendingStop == party?.id {
                let lease = consentID
                let _: SocialAck = try await api.request("PUT", ["parties", pendingStop,"sharing"], token:token, json:["enabled":false])
                if self.pendingStop == pendingStop, consentID == lease { self.pendingStop = nil }
            }
        } catch {
            guard rev == stateRevision, self.token == token else { return }
            if (error as? URLError)?.code == .cancelled || error is CancellationError { return }
            connected = false
            if api.managedAuth, user == nil, case SocialError.http(404, _) = error { needsProfile = true; connected = true; return }
            if case let SocialError.http(s, _) = error, s == 401 { fail(error, token:token) }
        }
    }
    func pulse(_ recorder: Recorder) async {
        guard !recorder.laboratory, !isolated else { return }
        // Detected trips are private drafts even if the user enabled sharing for an earlier or upcoming ordinary drive.
        if recorder.current?.automaticCandidate == true {
            stopSharing()
            await refresh()
            return
        }
        // Do not even consult the GPS recorder without affirmative, active foreground consent.
        if foreground, sharing, !isolated, !recorder.laboratory, !isPublishing,
           let api, let token, let p = party, let since = shareSince {
            if p.expiresAt <= Date().timeIntervalSince1970 { stopSharing(); return }
            if let d = recorder.current, d.state == .recording {
                if let driveID, driveID != d.id { stopSharing(); return }
                driveID = d.id
                if let point = recorder.fresh(Date()), point.time >= since,
                   lastPublished != point.time.timeIntervalSince1970 {
                    let coord = SocialFix(lat: point.latitude, lon: point.longitude, at: point.time.timeIntervalSince1970)
                    if coord.isFresh(at: Date(), maxAge: 8) {
                        let lease = consentID
                        isPublishing = true
                        do {
                            let _: SocialAck = try await api.request("PUT", ["parties",p.id,"location"], token:token,
                                json:["lat":coord.lat,"lon":coord.lon,"at":coord.at])
                            if consentID == lease { lastPublished = coord.at; shareNote = "Latest fix shared. No route history is sent." }
                        } catch {
                            if consentID == lease {
                                stopSharing()
                                shareNote = "Sharing stopped after a connection or consent error. Turn it on again to resume."
                            }
                        }
                        isPublishing = false
                    }
                }
            } else if driveID != nil { stopSharing() }
        }
        await refresh()
        if let p = party, p.expiresAt <= Date().timeIntervalSince1970 { clearParty(); stateRevision += 1 }
    }
}

struct SocialSessionBridge: ViewModifier {
    @ObservedObject var recorder: Recorder
    @ObservedObject var social: SocialStore
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content
            .onChange(of: phase, initial: true) { _, p in social.appIsActive(p == .active) }
            .onChange(of: recorder.current?.state) { _, state in
                if recorder.current?.automaticCandidate == true { social.stopSharing() }
                else { social.recordingChanged(state, id:recorder.current?.id) }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await social.pulse(recorder)
                    do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
                }
            }
    }
}

