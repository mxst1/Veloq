import ActivityKit
import Foundation
import UIKit

/// One local ActivityKit presentation for the real Recorder. The drive log is
/// the source of truth; no timer, GPS receiver, network or push token lives here.
@MainActor
final class DriveActivityManager {
    private typealias Card = Activity<DriveActivityAttributes>
    private typealias State = DriveActivityAttributes.ContentState

    private var card: Card?
    private var pending: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var generation: UInt = 0
    private var lastUpdateUptime: Double?
    private var suppressedSession: UUID?

    /// A crash/termination can leave a system activity even when the recorder
    /// has recovered in paused mode. End captured old cards, never restart them
    /// automatically. This is called exclusively for the normal recorder.
    func endOrphansOnLaunch() {
        let orphans = Card.activities
        guard !orphans.isEmpty else { return }
        ending = Task { @MainActor in
            for activity in orphans {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func begin(drive: Drive, units: UnitSystem, optedIn: Bool) {
        let allowed = ActivityAuthorizationInfo().areActivitiesEnabled
        guard DriveActivitySummary.canStart(
            drive: drive, optedIn: optedIn, realRecorder: true,
            foreground: UIApplication.shared.applicationState == .active,
            systemAllowed: allowed
        ), DriveActivitySummary(drive: drive, units: units, now: Date()) != nil else {
            end()
            return
        }
        // If the user dismissed the card, or the OS ended/staled it, the current
        // recording must not make a new card appear just from a callback.
        guard suppressedSession != drive.id else { return }
        if let card, card.attributes.sessionID == drive.id {
            observe(drive: drive, units: units, transition: true)
            return
        }
        end()
        if suppressedSession == drive.id { return }
        suppressedSession = nil
        let expected = generation
        if let closing = ending {
            // Never overlap a new card with an orphan/paused card still ending.
            // Pause, finish, failure or toggling off invalidates the token.
            Task { @MainActor [weak self] in
                await closing.value
                self?.requestCard(drive: drive, units: units, generation: expected)
            }
        } else {
            requestCard(drive: drive, units: units, generation: expected)
        }
    }

    private func requestCard(drive: Drive, units: UnitSystem, generation expected: UInt) {
        guard generation == expected, card == nil, suppressedSession != drive.id,
              UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              let summary = DriveActivitySummary(drive: drive, units: units, now: Date()) else { return }
        do {
            card = try Card.request(
                attributes: DriveActivityAttributes(sessionID: drive.id),
                content: content(summary), pushType: nil
            )
            lastUpdateUptime = ProcessInfo.processInfo.systemUptime
        } catch {
            // OS authorization, presentation limits or an unavailable extension
            // must never interrupt recording or lead to automatic retries.
            card = nil
            suppressedSession = drive.id
        }
    }

    /// Called only after an existing recording checkpoint/save succeeds.
    func observe(drive: Drive, units: UnitSystem, transition: Bool = false) {
        guard let card else { return }  // Updates cannot create a new activity.
        guard card.attributes.sessionID == drive.id, drive.state == .recording,
              drive.courseSession != true,
              ActivityAuthorizationInfo().areActivitiesEnabled else {
            end()
            return
        }
        switch card.activityState {
        case .active: break
        case .ended, .dismissed, .stale:
            suppressedSession = drive.id
            end()
            return
        default:
            suppressedSession = drive.id
            end()
            return
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard DriveActivitySummary.shouldPublish(
            lastUptime: lastUpdateUptime, nowUptime: uptime, transition: transition
        ), pending == nil else { return }
        guard let summary = DriveActivitySummary(drive: drive, units: units, now: Date()) else {
            end()
            return
        }
        lastUpdateUptime = uptime
        let next = content(summary)
        pending = Task { @MainActor [weak self] in
            guard let self, self.card?.id == card.id, !Task.isCancelled else { return }
            // Recheck after scheduling: the person or system may have revoked
            // permission/dismissed the activity since the checkpoint callback.
            guard ActivityAuthorizationInfo().areActivitiesEnabled,
                  case .active = card.activityState else {
                self.end()
                return
            }
            await card.update(next)
            if self.card?.id == card.id { self.pending = nil }
        }
    }

    /// Pause and finish pass the last committed frozen state and remove the card
    /// immediately. Failed saves, disable and orphan reconciliation remove it
    /// without presenting an inaccurate final total. Explicit resume can start
    /// a fresh card unless the system/user dismissed the same drive.
    func end(drive: Drive? = nil, units: UnitSystem = .metric) {
        generation &+= 1
        let old = card
        if let old {
            switch old.activityState {
            case .ended, .dismissed, .stale: suppressedSession = old.attributes.sessionID
            default: break
            }
        }
        card = nil
        lastUpdateUptime = nil
        let previous = pending
        pending = nil
        guard let old else { return }
        let final: ActivityContent<State>?
        if let drive, old.attributes.sessionID == drive.id, drive.state != .recording,
           let summary = DriveActivitySummary(drive: drive, units: units, now: Date()) {
            final = content(summary)
        } else { final = nil }
        // An old asynchronous update may already be in flight. End only after
        // it drains; subsequent observer calls cannot revive it. At most one
        // ActivityKit update is queued at any time.
        let previousEnding = ending
        ending = Task { @MainActor [weak self] in
            await previousEnding?.value
            await previous?.value
            // A dismissal can propagate while the previous update drains.
            // Recheck before our own end so an already queued explicit resume
            // cannot accidentally recreate a card the user just dismissed.
            switch old.activityState {
            case .ended, .dismissed, .stale:
                self?.suppressedSession = old.attributes.sessionID
            default: break
            }
            await old.end(final, dismissalPolicy: .immediate)
        }
    }

    private func content(_ summary: DriveActivitySummary) -> ActivityContent<State> {
        let phase: DriveActivityAttributes.Phase
        switch summary.phase {
        case .recording: phase = .recording
        case .paused: phase = .paused
        case .finished: phase = .finished
        }
        return ActivityContent(state: State(
            phase: phase, elapsedSeconds: summary.elapsedSeconds,
            elapsedAnchor: summary.elapsedAnchor, distanceText: summary.distanceText,
            updatedAt: summary.updatedAt
        ), staleDate: summary.staleAt)
    }
}
