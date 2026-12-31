import XCTest
@testable import VeloqCore

final class ShortcutDestinationTests: XCTestCase {
    func testEveryLauncherRoundTrips() {
        XCTAssertEqual(ShortcutDestination.allCases.count, 4)
        for destination in ShortcutDestination.allCases {
            XCTAssertEqual(destination.url.absoluteString, "veloq://open/" + destination.rawValue)
            XCTAssertEqual(ShortcutDestination.from(destination.url), destination)
        }
    }

    func testLauncherRejectsAnythingBeyondFixedNavigation() {
        let invalid = [
            "https://open/drive",
            "veloq://party/ABCDEFGH",
            "veloq://open",
            "veloq://open/",
            "veloq://open/start",
            "veloq://open/drive/",
            "veloq://open/drive/start",
            "veloq://open/%64rive",
            "veloq://open/../drive",
            "veloq://open/drive?start=true",
            "veloq://open/garage?vehicle=123",
            "veloq://open/drive#share",
            "veloq://user@open/drive",
            "veloq://open:443/drive"
        ]
        for string in invalid {
            guard let url = URL(string: string) else {
                XCTFail("Malformed test input: " + string)
                continue
            }
            XCTAssertNil(ShortcutDestination.from(url), string)
        }
    }
}
