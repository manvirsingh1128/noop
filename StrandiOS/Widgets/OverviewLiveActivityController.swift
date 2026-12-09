#if os(iOS)
import ActivityKit
import Combine
import Foundation
import UIKit

/// Personal fork: starts, updates and renews the all-day "Overview" Live Activity.
///
/// iOS only lets an app START a Live Activity while it is on screen, and ends every activity after at
/// most 8 hours. So: the activity is started (or renewed once it is older than `renewAfter`) whenever
/// the app becomes active, and it is UPDATED from the widget publish path, which also runs in the
/// background after strap syncs. The last values are kept in UserDefaults so a fresh process starts
/// the bar with real numbers instead of dashes.
@MainActor
final class OverviewLiveActivityController {
    static let shared = OverviewLiveActivityController()

    private var activity: Activity<OverviewActivityAttributes>?
    private var startedAt: Date?
    private var isStarting = false
    private var defaultsObserver: AnyCancellable?
    private let authInfo = ActivityAuthorizationInfo()
    weak var live: LiveState?

    /// Renew a little before iOS's 8-hour cut-off, so opening the app in the late afternoon keeps the bar
    /// alive into the night.
    private static let renewAfter: TimeInterval = 6 * 3600
    /// Shown greyed if no update arrives for this long.
    private static let staleAfter: TimeInterval = 3 * 3600

    private enum Keys {
        static let stress = "overview.last.stress"
        static let vo2 = "overview.last.vo2"
        static let charge = "overview.last.charge"
        static let started = "overview.startedAt"
    }

    private init() {
        // The Settings switch is shared with macOS and cannot call this iOS-only type, so follow the key.
        var lastEnabled = UnitPrefs.overviewLiveActivityEnabled()
        defaultsObserver = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                let enabled = UnitPrefs.overviewLiveActivityEnabled()
                guard enabled != lastEnabled else { return }
                lastEnabled = enabled
                if enabled { self?.appBecameActive() } else { self?.endAll() }
            }
    }

    // MARK: Entry points

    /// Foreground: start the bar if none is showing, or replace it when it is close to iOS's limit.
    func appBecameActive() {
        adoptExisting()
        guard UnitPrefs.overviewLiveActivityEnabled() else { endAll(); return }
        guard UIApplication.shared.applicationState == .active else { return }
        if let activity, activity.activityState == .active,
           let startedAt, Date().timeIntervalSince(startedAt) < Self.renewAfter {
            push(activity, currentState())
            return
        }
        // Too old, ended or dismissed: replace it.
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            activity = nil
        }
        request()
    }

    /// New figures from the publish path (foreground or background).
    func update(stress: Double?, vo2max: Double?, charge: Int?) {
        let d = UserDefaults.standard
        if let stress { d.set(stress, forKey: Keys.stress) }
        if let vo2max { d.set(vo2max, forKey: Keys.vo2) }
        if let charge { d.set(charge, forKey: Keys.charge) }
        adoptExisting()
        guard UnitPrefs.overviewLiveActivityEnabled() else { return }
        if let activity, activity.activityState == .active {
            push(activity, currentState())
        } else if UIApplication.shared.applicationState == .active {
            appBecameActive()
        }
    }

    // MARK: Helpers

    private func currentState() -> OverviewActivityAttributes.ContentState {
        let d = UserDefaults.standard
        let stress = d.object(forKey: Keys.stress) as? Double
        let vo2 = d.object(forKey: Keys.vo2) as? Double
        let charge = d.object(forKey: Keys.charge) as? Int
        return .init(stress: stress, stressLabel: stress.map(Self.label), vo2max: vo2, charge: charge,
                     updated: Date())
    }

    static func label(_ level: Double) -> String {
        if level < 1 { return "Basso" }
        if level < 2 { return "Medio" }
        return "Alto"
    }

    private func adoptExisting() {
        if activity == nil {
            activity = Activity<OverviewActivityAttributes>.activities.first { $0.activityState == .active }
            if activity != nil {
                startedAt = UserDefaults.standard.object(forKey: Keys.started) as? Date
            }
        }
    }

    private func request() {
        guard authInfo.areActivitiesEnabled else {
            live?.append(log: "Overview activity: not started — Live Activities are off for NOOP in iOS Settings")
            return
        }
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            let state = currentState()
            activity = try Activity.request(
                attributes: OverviewActivityAttributes(),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)),
                pushType: nil)
            let now = Date()
            startedAt = now
            UserDefaults.standard.set(now, forKey: Keys.started)
            live?.append(log: "Overview activity: started")
        } catch {
            activity = nil
            live?.append(log: "Overview activity: request refused — \(error)")
        }
    }

    private func push(_ activity: Activity<OverviewActivityAttributes>,
                      _ state: OverviewActivityAttributes.ContentState) {
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter))
        Task { await activity.update(content) }
    }

    private func endAll() {
        for a in Activity<OverviewActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        startedAt = nil
    }
}
#endif
