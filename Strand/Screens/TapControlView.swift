import SwiftUI
import StrandDesign

/// Personal fork: the "Tocchi" tab. Explains what each run of strap double-taps does, arms the strap
/// timer, edits the saved timers, and lets each command be tried from the phone.
struct TapControlView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    @ObservedObject private var timer = TapTimer.shared

    @State private var editing: TapTimer.Preset?

    var body: some View {
        ScreenScaffold(title: "Tocchi", subtitle: "Comanda timer e allenamenti toccando il bracciale") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                statusRow
                gesturesCard
                timerCard
                presetsCard
                tipsCard
            }
        }
        .sheet(item: $editing) { preset in
            PresetEditor(preset: preset) { updated in
                if let i = timer.presets.firstIndex(where: { $0.id == updated.id }) {
                    timer.presets[i] = updated
                } else {
                    timer.presets.append(updated)
                }
            } onDelete: { id in
                timer.presets.removeAll { $0.id == id }
            }
        }
        .onChangeCompat(of: timer.running) { ScreenIdle.keepAwake($0) }
    }

    // MARK: Status

    private var statusRow: some View {
        HStack(spacing: 10) {
            if live.bonded {
                StatePill("Bracciale collegato", tone: .positive)
            } else {
                StatePill("Bracciale non collegato", tone: .warning)
            }
            Spacer()
            if timer.running {
                StatePill("Timer in corso", tone: .accent, pulsing: true)
            } else if timer.armed {
                StatePill("Timer pronto", tone: .accent, showsDot: false)
            }
        }
    }

    // MARK: Gestures

    private var gesturesCard: some View {
        StrandCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Text("COMANDI").strandOverline()
                gestureRow(count: 1, title: "Avvia / ferma il timer",
                           detail: timer.armed ? "Attivo" : "Solo con il timer attivo (sotto)",
                           confirm: "2 vibrazioni = partito · 1 = fermato") {
                    model.dispatchTapSequence(1)
                }
                Divider().opacity(0.4)
                gestureRow(count: 2, title: model.activeWorkout == nil ? "Parte l'allenamento corsa" : "Chiudi e salva l'allenamento",
                           detail: model.activeWorkout == nil
                               ? "Se un allenamento è in corso, lo chiude e lo salva"
                               : "Sotto 1 minuto non viene salvato",
                           confirm: "2 vibrazioni doppie = partito · 3 brevi = chiuso") {
                    model.dispatchTapSequence(2)
                }
                Divider().opacity(0.4)
                gestureRow(count: 3, title: "Cambia timer",
                           detail: timer.armed ? "Passa al timer successivo" : "Solo con il timer attivo (sotto)",
                           confirm: "Vibra tante volte quanto il numero del timer scelto") {
                    model.dispatchTapSequence(3)
                }
            }
        }
    }

    private func gestureRow(count: Int, title: String, detail: String, confirm: String,
                            test: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                Text("\(count)×")
                    .font(StrandFont.number(22, weight: .bold))
                    .foregroundStyle(StrandPalette.accent)
                Text("doppio\ntocco").font(StrandFont.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .frame(width: 58)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                Text(detail).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                Text(confirm).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: 0)
            Button("Prova", action: test)
                .buttonStyle(.bordered)
                .tint(StrandPalette.accent)
        }
    }

    // MARK: Timer

    private var timerCard: some View {
        StrandCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $timer.armed) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Timer con il bracciale").font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("Quando è attivo, 1 doppio tocco avvia il timer e 3 lo cambiano.")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                .tint(StrandPalette.accent)

                if let p = timer.selected {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                            Text(phaseText).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                        }
                        Spacer()
                        Text(TapTimer.clock(timer.remaining))
                            .font(StrandFont.number(40, weight: .bold))
                            .foregroundStyle(timer.phase == .rest ? StrandPalette.textSecondary : StrandPalette.accent)
                            .contentTransition(.numericText())
                    }
                    HStack {
                        Button(timer.running ? "Ferma" : "Avvia") { timer.toggle() }
                            .buttonStyle(.borderedProminent)
                            .tint(StrandPalette.accent)
                        Button("Timer successivo") { timer.selectNext() }
                            .buttonStyle(.bordered)
                            .tint(StrandPalette.accent)
                    }
                }
            }
        }
    }

    private var phaseText: String {
        guard let p = timer.selected else { return "" }
        switch timer.phase {
        case .idle: return p.summary
        case .work: return p.isInterval ? "Lavoro · giro \(timer.round) di \(p.rounds)" : "In corso"
        case .rest: return "Pausa · giro \(timer.round) di \(p.rounds)"
        case .done: return "Finito"
        }
    }

    // MARK: Presets

    private var presetsCard: some View {
        StrandCard(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Text("I TUOI TIMER").strandOverline()
                ForEach(Array(timer.presets.enumerated()), id: \.element.id) { index, p in
                    Button {
                        timer.selectedIndex = index
                    } label: {
                        HStack {
                            Text("\(index + 1)")
                                .font(StrandFont.bodyNumber)
                                .frame(width: 24)
                                .foregroundStyle(StrandPalette.textTertiary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                                Text(p.summary).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                            }
                            Spacer()
                            if index == timer.selectedIndex {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(StrandPalette.accent)
                            }
                            Button { editing = p } label: {
                                Image(systemName: "slider.horizontal.3")
                            }
                            .buttonStyle(.borderless)
                            .tint(StrandPalette.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    editing = TapTimer.Preset(name: "Nuovo timer", workSeconds: 60, restSeconds: 0, rounds: 1)
                } label: {
                    Label("Aggiungi timer", systemImage: "plus.circle.fill")
                }
                .tint(StrandPalette.accent)
            }
        }
    }

    // MARK: Tips

    private var tipsCard: some View {
        StrandCard(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("COME FUNZIONA").strandOverline()
                Text("Il WHOOP 4.0 riconosce solo il doppio tocco. Per dare un comando fai uno, due o tre doppi tocchi di fila: NOOP aspetta circa 2 secondi e mezzo dopo l'ultimo e poi esegue.")
                Text("Tra un doppio tocco e l'altro lascia passare circa un secondo: due doppi tocchi nello stesso secondo il bracciale li conta come uno.")
                Text("Alla fine degli intervalli il bracciale fa una vibrazione lunghissima.")
                Text("Il bracciale deve essere collegato e NOOP aperta o in sottofondo. Mentre il timer va, NOOP tiene acceso il battito in diretta così funziona anche a telefono bloccato.")
            }
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }
}

/// Edit one saved timer.
private struct PresetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var preset: TapTimer.Preset
    let onSave: (TapTimer.Preset) -> Void
    let onDelete: (UUID) -> Void

    init(preset: TapTimer.Preset, onSave: @escaping (TapTimer.Preset) -> Void, onDelete: @escaping (UUID) -> Void) {
        _preset = State(initialValue: preset)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nome") {
                    TextField("Nome", text: $preset.name)
                }
                Section("Durata") {
                    Stepper("Lavoro: \(TapTimer.clock(preset.workSeconds))", value: $preset.workSeconds, in: 5...7200, step: 5)
                    Stepper("Giri: \(preset.rounds)", value: $preset.rounds, in: 1...99)
                    if preset.rounds > 1 {
                        Stepper("Pausa: \(TapTimer.clock(preset.restSeconds))", value: $preset.restSeconds, in: 0...3600, step: 5)
                    }
                }
                Section {
                    Button("Elimina timer", role: .destructive) {
                        onDelete(preset.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Timer")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        if preset.rounds <= 1 { preset.restSeconds = 0 }
                        onSave(preset)
                        dismiss()
                    }
                }
            }
        }
    }
}
