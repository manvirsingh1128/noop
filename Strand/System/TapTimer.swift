import Foundation
import SwiftUI

/// Personal fork: a strap-controlled timer.
///
/// The WHOOP 4.0 only reports ONE gesture, a double-tap, so `AppModel` counts double-taps that land
/// close together and turns the count into a command:
///   - 1 double-tap  → start / stop this timer (only while it is armed on the phone)
///   - 2 double-taps → start a Running workout, or end and save the running one (always)
///   - 3 double-taps → switch to the next saved timer (only while armed)
///
/// The timer runs on the phone and fires strap buzzes as cues. A plain timer is a preset with one
/// round and no rest; an interval timer has several rounds. The end of the session is a very long buzz.
@MainActor
final class TapTimer: ObservableObject {
    static let shared = TapTimer()

    struct Preset: Codable, Identifiable, Equatable {
        var id = UUID()
        var name: String
        var workSeconds: Int
        var restSeconds: Int
        var rounds: Int

        var isInterval: Bool { rounds > 1 }

        var totalSeconds: Int { workSeconds * max(1, rounds) + restSeconds * max(0, rounds - 1) }

        var summary: String {
            if isInterval {
                return "\(rounds) × \(TapTimer.clock(workSeconds)) lavoro / \(TapTimer.clock(restSeconds)) pausa"
            }
            return TapTimer.clock(workSeconds)
        }
    }

    enum Phase: Equatable { case idle, work, rest, done }

    // MARK: Persisted settings

    @Published var armed: Bool { didSet { defaults.set(armed, forKey: Keys.armed) } }
    @Published var presets: [Preset] { didSet { savePresets() } }
    @Published var selectedIndex: Int { didSet { defaults.set(selectedIndex, forKey: Keys.selected) } }

    // MARK: Run state

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var round: Int = 1
    @Published private(set) var remaining: Int = 0

    var running: Bool { phase == .work || phase == .rest }

    var selected: Preset? {
        guard presets.indices.contains(selectedIndex) else { return presets.first }
        return presets[selectedIndex]
    }

    /// Strap buzz sink, wired by `AppModel` (loops = buzz length). No-op until wired.
    var buzz: (UInt8) -> Void = { _ in }
    /// Asks for the strap's live heart-rate stream while a timer runs (wired by `AppModel`). Its
    /// once-a-second samples keep iOS waking the app with the phone locked, so the cues stay on time.
    var keepAwake: (Bool) -> Void = { _ in }
    private var keepingAwake = false
    private var phaseEndsAt = Date.distantFuture

    private let defaults = UserDefaults.standard
    private var ticker: Timer?
    private var finishWork: [DispatchWorkItem] = []

    private enum Keys {
        static let armed = "tapTimer.armed"
        static let presets = "tapTimer.presets"
        static let selected = "tapTimer.selected"
    }

    static let defaultPresets: [Preset] = [
        Preset(name: "2 minuti", workSeconds: 120, restSeconds: 0, rounds: 1),
        Preset(name: "3 minuti", workSeconds: 180, restSeconds: 0, rounds: 1),
        Preset(name: "Intervalli 30/15", workSeconds: 30, restSeconds: 15, rounds: 8),
    ]

    private init() {
        armed = defaults.bool(forKey: Keys.armed)
        if let data = defaults.data(forKey: Keys.presets),
           let saved = try? JSONDecoder().decode([Preset].self, from: data), !saved.isEmpty {
            presets = saved
        } else {
            presets = Self.defaultPresets
        }
        selectedIndex = defaults.integer(forKey: Keys.selected)
        if !presets.indices.contains(selectedIndex) { selectedIndex = 0 }
        remaining = selected?.workSeconds ?? 0
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: Keys.presets) }
        if !presets.indices.contains(selectedIndex) { selectedIndex = max(0, presets.count - 1) }
    }

    // MARK: Commands

    /// 1 double-tap: start when idle, stop when running.
    func toggle() {
        if running { stop(confirm: true) } else { start() }
    }

    func start() {
        guard let p = selected else { return }
        cancelFinishBuzz()
        round = 1
        phase = .work
        remaining = max(1, p.workSeconds)
        phaseEndsAt = Date().addingTimeInterval(TimeInterval(remaining))
        setKeepAwake(true)
        buzz(2)   // "started"
        startTicker()
    }

    func stop(confirm: Bool = false) {
        ticker?.invalidate(); ticker = nil
        cancelFinishBuzz()
        setKeepAwake(false)
        phase = .idle
        round = 1
        remaining = selected?.workSeconds ?? 0
        if confirm { buzz(1) }
    }

    /// 3 double-taps: move to the next saved timer. Confirms with one buzz per position (1st timer =
    /// 1 buzz, 2nd = 2 …) so the wrist tells you which one is now selected.
    func selectNext() {
        guard !presets.isEmpty else { return }
        if running { stop() }
        selectedIndex = (selectedIndex + 1) % presets.count
        remaining = selected?.workSeconds ?? 0
        let count = selectedIndex + 1
        for i in 0..<count {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(i * 1300)) { [weak self] in
                self?.buzz(1)
            }
        }
    }

    // MARK: Ticking

    private func startTicker() {
        ticker?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(now: Date()) }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// Driven by the 1 s ticker AND by every live heart-rate sample (see `AppModel`), so it keeps time
    /// from the wall clock: if iOS held the app back for a few seconds it catches up instead of drifting.
    func tick(now: Date = Date()) {
        guard running, let p = selected else { return }
        var cue: UInt8? = nil
        var finished = false
        while running, now >= phaseEndsAt {
            switch phase {
            case .work:
                if round >= max(1, p.rounds) {
                    finished = true
                    phase = .done
                } else if p.restSeconds > 0 {
                    phase = .rest
                    phaseEndsAt = phaseEndsAt.addingTimeInterval(TimeInterval(p.restSeconds))
                    cue = 1            // short cue into rest
                } else {
                    round += 1
                    phaseEndsAt = phaseEndsAt.addingTimeInterval(TimeInterval(max(1, p.workSeconds)))
                    cue = 3            // next round
                }
            case .rest:
                round += 1
                phase = .work
                phaseEndsAt = phaseEndsAt.addingTimeInterval(TimeInterval(max(1, p.workSeconds)))
                cue = 3                // strong cue into work
            default:
                break
            }
        }
        if finished { finish(); return }
        remaining = max(0, Int(phaseEndsAt.timeIntervalSince(now).rounded(.up)))
        if let cue { buzz(cue) }
    }

    /// End of the whole session: a VERY long buzz. Built from the 3-loop pattern that is confirmed to
    /// play on a WHOOP 4.0, re-sent back to back for about ten seconds so it can't be mistaken for a
    /// round change.
    private func finish() {
        ticker?.invalidate(); ticker = nil
        phase = .done
        remaining = 0
        cancelFinishBuzz()
        setKeepAwake(false)
        for i in 0..<7 {
            let item = DispatchWorkItem { [weak self] in self?.buzz(3) }
            finishWork.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(i * 1500), execute: item)
        }
    }

    private func setKeepAwake(_ on: Bool) {
        guard on != keepingAwake else { return }
        keepingAwake = on
        keepAwake(on)
    }

    private func cancelFinishBuzz() {
        finishWork.forEach { $0.cancel() }
        finishWork.removeAll()
    }

    // MARK: Formatting

    nonisolated static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
