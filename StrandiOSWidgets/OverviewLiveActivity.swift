import WidgetKit
import SwiftUI
import ActivityKit
import StrandDesign

/// Personal fork: the "Overview" Live Activity — one slim row on the Lock Screen with today's stress,
/// VO2max and Charge, and the same two headline numbers in the Dynamic Island.
struct OverviewLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OverviewActivityAttributes.self) { context in
            // Lock Screen: a single short row, so the bar stays low rather than a tall card.
            HStack(spacing: 0) {
                overviewStat(icon: "waveform.path", tint: stressTint(context.state.stress),
                             label: "Stress",
                             value: stressText(context.state.stress),
                             sub: context.state.stressLabel)
                Spacer(minLength: 8)
                overviewStat(icon: "lungs.fill", tint: StrandPalette.metricCyan,
                             label: "VO₂max",
                             value: context.state.vo2max.map { String(format: "%.0f", $0) } ?? "–",
                             sub: nil)
                Spacer(minLength: 8)
                overviewStat(icon: "bolt.heart.fill", tint: StrandPalette.chargeColor,
                             label: "Charge",
                             value: context.state.charge.map { "\($0)%" } ?? "–",
                             sub: nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .opacity(context.isStale ? 0.6 : 1)
            .activityBackgroundTint(StrandPalette.surfaceBase)
            .activitySystemActionForegroundColor(StrandPalette.textPrimary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(stressText(context.state.stress), systemImage: "waveform.path")
                        .foregroundStyle(stressTint(context.state.stress))
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Label(context.state.vo2max.map { String(format: "%.0f", $0) } ?? "–", systemImage: "lungs.fill")
                        .foregroundStyle(StrandPalette.metricCyan)
                        .font(.headline)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: "waveform.path").foregroundStyle(stressTint(context.state.stress))
                    Text(stressText(context.state.stress)).monospacedDigit()
                }
            } compactTrailing: {
                HStack(spacing: 3) {
                    Image(systemName: "lungs.fill").foregroundStyle(StrandPalette.metricCyan)
                    Text(context.state.vo2max.map { String(format: "%.0f", $0) } ?? "–").monospacedDigit()
                }
            } minimal: {
                Image(systemName: "waveform.path").foregroundStyle(stressTint(context.state.stress))
            }
        }
    }
}

private func stressText(_ level: Double?) -> String {
    level.map { String(format: "%.1f", $0) } ?? "–"
}

/// Green under 1, amber under 2, critical from 2 up (the shared 0–3 stress scale).
private func stressTint(_ level: Double?) -> Color {
    guard let level else { return StrandPalette.textSecondary }
    if level < 1 { return StrandPalette.statusPositive }
    if level < 2 { return StrandPalette.statusWarning }
    return StrandPalette.statusCritical
}

@ViewBuilder
private func overviewStat(icon: String, tint: Color, label: String, value: String, sub: String?) -> some View {
    HStack(spacing: 8) {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundStyle(StrandPalette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(StrandPalette.textPrimary)
                if let sub {
                    Text(sub).font(.caption2).foregroundStyle(tint)
                }
            }
        }
    }
    .fixedSize()
}
