import ActivityKit
import Foundation

/// Shared app/extension wire contract. No route, location, vehicle name,
/// speed, course result, account or sensor data enters ActivityKit.
struct DriveActivityAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable {
        case recording, paused, finished
    }

    struct ContentState: Codable, Hashable {
        var phase: Phase
        var elapsedSeconds: Int
        var elapsedAnchor: Date?
        var distanceText: String
        var updatedAt: Date
    }

    var sessionID: UUID
}
