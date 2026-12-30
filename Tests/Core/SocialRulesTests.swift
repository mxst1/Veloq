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
}

