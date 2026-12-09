#if os(iOS)
import Foundation
import ActivityKit

/// Personal fork: the "Overview" Live Activity, a slim bar that stays on the Lock Screen (and in the
/// Dynamic Island) with today's stress, VO2max and Charge.
///
/// A separate activity type from live HR, sync and Lift Log: it answers a different question ("how am I
/// today?") and lives all day rather than for one session. iOS ends any Live Activity after 8 hours, so
/// the app starts a fresh one whenever it is opened and the current one is older than that.
public struct OverviewActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// Latest scored stress hour on the shared 0–3 scale, nil when nothing is scored yet today.
        public var stress: Double?
        /// "Basso" / "Medio" / "Alto", resolved app-side.
        public var stressLabel: String?
        /// Latest VO2max estimate (ml/kg/min).
        public var vo2max: Double?
        /// Today's Charge (recovery), 0–100.
        public var charge: Int?
        public var updated: Date

        public init(stress: Double?, stressLabel: String?, vo2max: Double?, charge: Int?, updated: Date) {
            self.stress = stress
            self.stressLabel = stressLabel
            self.vo2max = vo2max
            self.charge = charge
            self.updated = updated
        }
    }

    public init() {}
}
#endif
