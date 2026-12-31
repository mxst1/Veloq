import XCTest
@testable import VeloqCore

final class SocialRulesTests: XCTestCase {
    func testInviteContainsOnlyAnEightCharacterCode() throws {
        let invite = try XCTUnwrap(SocialInvite.link(for:" a2bc3def "))
        XCTAssertEqual(invite.absoluteString, "veloq://party/A2BC3DEF")
        XCTAssertEqual(SocialInvite.code(from:invite), "A2BC3DEF")
        for raw in ["veloq://other/A2BC3DEF", "https://party/A2BC3DEF", "veloq://u@party/A2BC3DEF",
                    "veloq://party:80/A2BC3DEF", "veloq://party/A2BC3DEF#tracker", "veloq://party/%412BC3DEF",
                    "veloq://party/A2BC3DEF?server=https://other.example", "veloq://party/A2BC3DEF/location",
                    "veloq://party/ABCD123", "veloq://party/ABCD12345"] {
            XCTAssertNil(SocialInvite.code(from:try XCTUnwrap(URL(string:raw))),raw)
        }
        XCTAssertNil(SocialInvite.normalize("AB/12345"))
        XCTAssertNil(SocialInvite.normalize("ß123456"))
    }
    func testTransportRequiresAnOriginNotAnInviteOrCredential() throws {
        XCTAssertEqual(SocialEndpoint.origin("HTTPS://EXAMPLE.COM:443/",allowLocalHTTP:false)?.absoluteString,"https://example.com")
        XCTAssertEqual(SocialEndpoint.origin("http://127.0.0.1:8765",allowLocalHTTP:true)?.host,"127.0.0.1")
        for raw in ["localhost:9000","file:///tmp/","https://user:pass@example.com",
                    "https://a.example?debug=1","https://a.example/v1","https://a.example#preview",
                    "http://192.168.1.50:8765","http://localhost.example:8765","http://localhost@public.example",
                    "http://127.0.0.2", "https://example.com:0"] {
            XCTAssertNil(SocialEndpoint.origin(raw,allowLocalHTTP:true),raw)
        }
        XCTAssertNil(SocialEndpoint.origin("http://localhost:8765",allowLocalHTTP:false))
    }
    func testHostedConfigurationAllowsOnlySupabaseHTTPSAndPublicKey() throws {
        let testKey = "sb_publishable_fixture_key-not-real"
        let valid = try XCTUnwrap(SocialHostedConfig(url:"https://fixture-test.supabase.co",key:testKey))
        XCTAssertEqual(valid.origin.absoluteString,"https://fixture-test.supabase.co")
        for url in ["http://fixture-test.supabase.co", "https://fixture-test.supabase.co:1234", "https://fixture-test.supabase.co/rest/v1",
                    "https://fixture-test.supabase.co.other.example", "https://supabase.co", "https://a.b.supabase.co",
                    "https://fixture-test.supabase.co?key=x", "https://user@fixture-test.supabase.co", "https://unrelated.example"] {
            XCTAssertNil(SocialHostedConfig(url:url,key:testKey),url)
        }
        for key in ["", "sb_secret_do-not-ship", "eyJlegacy.jwt.role", "sb_publishable_", "sb_publishable_fixture key with spaces", "$(VELOQ_SUPABASE_PUBLISHABLE_KEY)"] {
            XCTAssertNil(SocialHostedConfig(url:valid.origin.absoluteString,key:key))
        }
    }
    func testOldAndFuturePositionsAreNotMapPins() {
        let now = Date(timeIntervalSince1970:1_800_000_000)
        XCTAssertTrue(SocialFix(lat:30,lon:100,at:now.timeIntervalSince1970-29).isFresh(at:now))
        XCTAssertFalse(SocialFix(lat:30,lon:100,at:now.timeIntervalSince1970-31).isFresh(at:now))
        XCTAssertFalse(SocialFix(lat:30,lon:100,at:now.timeIntervalSince1970+5).isFresh(at:now))
        XCTAssertFalse(SocialFix(lat:91,lon:100,at:now.timeIntervalSince1970).isFresh(at:now))
    }
    func testDecodeServerContractAndDeletedTombstone() throws {
        let data = Data(#"{"party":{"id":"p","name":"Sunday drive","code":"AB12CD34","hostID":"u","expiresAt":1800007200,"members":[{"user":{"id":"u","handle":"driver","displayName":"Driver"},"sharing":false,"location":null}]}}"#.utf8)
        let state = try JSONDecoder().decode(SocialCurrent.self,from:data)
        XCTAssertEqual(state.party?.members.first?.id,"u")
        XCTAssertNil(state.party?.members.first?.location)
        XCTAssertNil(try JSONDecoder().decode(SocialCurrent.self,from:Data(#"{"party":null}"#.utf8)).party)
        let changes = Data(#"{"items":[{"id":"drive","revision":2,"deleted":true}],"next":2,"more":false}"#.utf8)
        let page = try JSONDecoder().decode(SocialSummaryPage.self,from:changes)
        XCTAssertTrue(page.items[0].deleted)
        XCTAssertNil(page.items[0].distanceM)
    }
    func testExplicitGarageCardContainsOnlyReviewedFields() throws {
        var car = Vehicle()
        car.make = "Mazda"; car.model = "MX-5"; car.nickname = "  Roadster  "
        car.year = "2026"; car.trim = "Private trim"; car.modifications = "Private notes"
        car.photo = Data("private photo".utf8); car.power = "private power"
        let card = SocialGarageVehicle(vehicle:car)
        XCTAssertEqual(card.id,car.id.uuidString.lowercased())
        XCTAssertEqual(card.publishFields,["label":"Roadster","make":"Mazda","model":"MX-5"])
        XCTAssertTrue(card.valid)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(card)) as? [String:Any])
        XCTAssertEqual(Set(encoded.keys),Set(["id","label","make","model"]))
        XCTAssertFalse(SocialGarageVehicle(id:card.id,label:"\n",make:"",model:"").valid)
        XCTAssertFalse(SocialGarageVehicle(id:card.id,label:"Private\naddress",make:"",model:"").valid)
        XCTAssertFalse(SocialGarageVehicle(id:card.id,label:String(repeating:"x",count:61),make:"",model:"").valid)
        XCTAssertFalse(SocialGarageVehicle(id:"not-a-uuid",label:"Roadster",make:"",model:"").valid)
    }
    func testFriendProfileAndExportDecodeOptionalSharedCards() throws {
        let data = Data(#"{"user":{"id":"friend","handle":"roadster","displayName":"Driver"},"garage":[{"id":"11111111-1111-4111-8111-111111111111","label":"Weekend car","make":"Mazda","model":"MX-5"}]}"#.utf8)
        let profile = try JSONDecoder().decode(SocialFriendProfile.self,from:data)
        XCTAssertEqual(profile.garage.first?.detail,"Mazda MX-5")
        XCTAssertEqual(profile.user.id,"friend")
        let base = #""user":{"id":"friend","handle":"roadster","displayName":"Driver"},"friends":{"friends":[],"incoming":[],"outgoing":[]},"summaries":[]"#
        let old = try JSONDecoder().decode(SocialArchive.self,from:Data(("{"+base+"}").utf8))
        XCTAssertNil(old.garage)
        let next = try JSONDecoder().decode(SocialArchive.self,from:Data(("{"+base+#", "garage":[{"id":"11111111-1111-4111-8111-111111111111","label":"Weekend car","make":"Mazda","model":"MX-5"}]}"#).utf8))
        XCTAssertEqual(next.garage?.first?.label,"Weekend car")
    }
    func testPartyBoardHidesPrivateStaleAndExpiredPins() {
        let now = Date(timeIntervalSince1970:1_800_000_000)
        let pin = SocialFix(lat:1,lon:1,at:now.timeIntervalSince1970-2)
        let old = SocialFix(lat:1,lon:1,at:now.timeIntervalSince1970-31)
        let live = SocialMember(user:.init(id:"a",handle:"a",displayName:"A"),sharing:true,location:pin)
        let stale = SocialMember(user:.init(id:"b",handle:"b",displayName:"B"),sharing:true,location:old)
        let privateMember = SocialMember(user:.init(id:"c",handle:"c",displayName:"C"),sharing:false,location:pin)
        let party = SocialParty(id:"party",name:"Meetup",code:"AB12CD34",hostID:"a",expiresAt:now.timeIntervalSince1970+10,members:[live,stale,privateMember])
        XCTAssertEqual(party.liveMembers(at:now).map(\.id),["a"])
        XCTAssertTrue(party.liveMembers(at:now.addingTimeInterval(11)).isEmpty)
    }
}

