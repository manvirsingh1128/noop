import SwiftUI
import StrandDesign
import StrandAnalytics

/// Personal fork: "Ora di andare a letto". Works back from tomorrow's wake time (the Alarms screen's wake
/// time, honouring per-day overrides) by the sleep you need tonight:
///   base need (Alarms / wind-down sleep need, default 8 h)
/// + part of the current sleep debt (half of it, at most 1 h a night)
/// + extra recovery after a hard day (Effort ≥ 50 → +15 min, ≥ 70 → +30 min)
/// + ~15 min to fall asleep.
@MainActor
enum BedtimePlanner {
    struct Plan: Equatable {
        let bedtime: Date
        let wake: Date
        let baseNeedMin: Int
        let debtRepayMin: Int
        let effortExtraMin: Int
        let latencyMin: Int
        var sleepTargetMin: Int { baseNeedMin + debtRepayMin + effortExtraMin }
    }

    static let latencyMin = 15

    static func plan(now: Date = Date(), calendar: Calendar = .current,
                     baseNeedMin: Int, debtMin: Double, effort: Double?) -> Plan {
        let wake = nextWake(after: now, calendar: calendar)
        let repay = roundTo5(min(max(debtMin, 0) * 0.5, 60))
        let extra: Int
        switch effort ?? 0 {
        case 70...: extra = 30
        case 50..<70: extra = 15
        default: extra = 0
        }
        let total = baseNeedMin + repay + extra + latencyMin
        let bed = wake.addingTimeInterval(TimeInterval(-total * 60))
        return Plan(bedtime: bed, wake: wake, baseNeedMin: baseNeedMin, debtRepayMin: repay,
                    effortExtraMin: extra, latencyMin: latencyMin)
    }

    /// The next wake instant after `now`: today's wake time if it is still ahead (and at least 3 h away,
    /// so an evening read targets tomorrow), otherwise tomorrow's (per-weekday override aware).
    static func nextWake(after now: Date, calendar: Calendar) -> Date {
        for offset in 0...2 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            let minutes = WindDownNudge.wakeMinutes(forWeekday: weekday)
            let wake = day.addingTimeInterval(TimeInterval(minutes * 60))
            if wake.timeIntervalSince(now) > 3 * 3600 { return wake }
        }
        return now.addingTimeInterval(8 * 3600)
    }

    private static func roundTo5(_ m: Double) -> Int { Int((m / 5).rounded()) * 5 }
}

struct BedtimeCard: View {
    let model: SleepModel?
    let effort: Double?

    private static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        let debt = max(0, -(model?.sleepDebtLedger.balanceMin ?? 0))
        let plan = BedtimePlanner.plan(baseNeedMin: WindDownNudge.sleepNeedMinutes, debtMin: debt, effort: effort)
        NoopCard(tint: StrandPalette.restColor) {
            VStack(alignment: .leading, spacing: 12) {
                Text("ORA DI ANDARE A LETTO").strandOverline()
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Self.hhmm.string(from: plan.bedtime))
                        .font(StrandFont.number(40, weight: .bold))
                        .foregroundStyle(StrandPalette.accent)
                    Text("per svegliarti alle \(Self.hhmm.string(from: plan.wake))")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                Text("Obiettivo: \(Self.duration(plan.sleepTargetMin)) di sonno")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                VStack(alignment: .leading, spacing: 4) {
                    row("Bisogno di base", plan.baseNeedMin)
                    if plan.debtRepayMin > 0 { row("Recupero debito di sonno", plan.debtRepayMin) }
                    if plan.effortExtraMin > 0 { row("Giornata faticosa", plan.effortExtraMin) }
                    row("Per addormentarti", plan.latencyMin)
                }
                Text("La sveglia si cambia in Altro → Sveglie.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
    }

    private func row(_ label: String, _ minutes: Int) -> some View {
        HStack {
            Text(label).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            Spacer()
            Text("+\(Self.duration(minutes))").font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textPrimary)
        }
    }

    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
