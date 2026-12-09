import SwiftUI
import StrandDesign

/// Personal fork: the hidden, code-locked "Persone" notes. Opened from a long press at the bottom of
/// Altro. Locks itself as soon as the app leaves the screen.
struct PeopleVaultView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var code: String?
    @State private var people: [PeoplePerson] = []
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Group {
                if let code {
                    PeopleListView(people: $people)
                        .onChangeCompat(of: people) { list in persist(list, code: code) }
                } else {
                    PeopleLockView { entered, isNew in
                        if isNew {
                            people = []
                            persist([], code: entered)
                            code = entered
                            return true
                        }
                        guard let list = try? PeopleVault.load(code: entered) else { return false }
                        people = list
                        code = entered
                        return true
                    }
                }
            }
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { lock(); dismiss() }
                }
            }
            .alert("Salvataggio non riuscito", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(saveError ?? "") }
        }
        .onChangeCompat(of: scenePhase) { phase in
            if phase != .active { lock(); dismiss() }
        }
    }

    private func persist(_ list: [PeoplePerson], code: String) {
        do { try PeopleVault.save(list, code: code) } catch { saveError = "\(error)" }
    }

    private func lock() {
        code = nil
        people = []
    }
}

// MARK: - Lock

private struct PeopleLockView: View {
    /// (code, isNew) → accepted.
    let unlock: (String, Bool) -> Bool

    @State private var entered = ""
    @State private var firstEntry: String?
    @State private var message: String?
    @State private var exists = PeopleVault.exists
    @State private var restoreNote: String?

    private var isSetup: Bool { !exists }

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(StrandPalette.accent)
            Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
            HStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < entered.count ? StrandPalette.accent : StrandPalette.textTertiary.opacity(0.3))
                        .frame(width: 14, height: 14)
                }
            }
            if let message {
                Text(message).font(StrandFont.footnote).foregroundStyle(StrandPalette.statusCritical)
            }
            keypad
            if isSetup {
                VStack(spacing: 6) {
                    Button("Ripristina dal backup") {
                        if PeopleVault.restoreFromBackupFolder() {
                            exists = true
                            restoreNote = "Backup trovato: inserisci il codice."
                        } else {
                            restoreNote = "Nessun backup trovato nella cartella di backup (se è su iCloud riprova tra poco)."
                        }
                    }
                    .tint(StrandPalette.accent)
                    if let restoreNote {
                        Text(restoreNote).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            Spacer()
        }
        .padding()
    }

    private var title: String {
        if !isSetup { return "Inserisci il codice" }
        return firstEntry == nil ? "Scegli un codice di 4 cifre" : "Ripeti il codice"
    }

    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "⌫"]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(78), spacing: 18), count: 3), spacing: 14) {
            ForEach(keys, id: \.self) { k in
                if k.isEmpty {
                    Color.clear.frame(height: 64)
                } else {
                    Button { press(k) } label: {
                        Text(k)
                            .font(StrandFont.number(26, weight: .medium))
                            .frame(width: 70, height: 64)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .background(Circle().fill(StrandPalette.textTertiary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func press(_ k: String) {
        message = nil
        if k == "⌫" { if !entered.isEmpty { entered.removeLast() }; return }
        guard entered.count < 4 else { return }
        entered += k
        guard entered.count == 4 else { return }
        let value = entered
        entered = ""
        if isSetup {
            if let first = firstEntry {
                if first == value {
                    _ = unlock(value, true)
                } else {
                    firstEntry = nil
                    message = "I codici non coincidono, riprova."
                }
            } else {
                firstEntry = value
            }
        } else if !unlock(value, false) {
            message = "Codice sbagliato."
        }
    }
}

// MARK: - List

private struct PeopleListView: View {
    @Binding var people: [PeoplePerson]
    @State private var adding: PeoplePerson?

    private var sorted: [Binding<PeoplePerson>] {
        $people.sorted {
            ($0.wrappedValue.lastEntry?.date ?? .distantPast) > ($1.wrappedValue.lastEntry?.date ?? .distantPast)
        }
    }

    var body: some View {
        List {
            if people.isEmpty {
                Text("Nessuna persona ancora. Tocca + per aggiungerne una.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            ForEach(sorted) { $person in
                NavigationLink {
                    PersonDetailView(person: $person) {
                        // After the pop animation, so the detail's binding never outlives its row.
                        let id = person.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            people.removeAll { $0.id == id }
                        }
                    }
                } label: {
                    PersonRow(person: person)
                }
            }
            if FolderBackup.folderDiesWithApp {
                Section {
                    Text("Attenzione: la cartella di backup è dentro NOOP e verrebbe cancellata insieme all'app. Per non perdere niente scegli una cartella su iCloud Drive in Altro → Backup & Sync. Il file delle persone è criptato con il tuo codice.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.statusWarning)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Persone")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = PeoplePerson(name: "", relation: "Amico") } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $adding) { draft in
            PersonEditor(person: draft) { people.append($0) }
        }
    }
}

private struct PersonRow: View {
    let person: PeoplePerson

    var body: some View {
        HStack(spacing: 12) {
            Text(String(person.name.prefix(1)).uppercased())
                .font(StrandFont.headline)
                .frame(width: 36, height: 36)
                .background(Circle().fill(StrandPalette.accent.opacity(0.2)))
                .foregroundStyle(StrandPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Text(subtitle).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer()
            if let last = person.lastEntry {
                Text(PeopleVault.feelings[max(0, min(4, last.feeling - 1))].emoji)
            }
        }
    }

    private var subtitle: String {
        var parts = [person.relation]
        if let last = person.lastEntry {
            parts.append("ultima nota \(last.date.formatted(.relative(presentation: .named)))")
        }
        parts.append("\(person.entries.count) note")
        return parts.joined(separator: " · ")
    }
}

// MARK: - Detail

private struct PersonDetailView: View {
    @Binding var person: PeoplePerson
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var newEntry: PeopleEntry?
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                LabeledContent("Rapporto", value: person.relation)
                if let since = person.since {
                    LabeledContent("Conosciuto", value: since.formatted(date: .abbreviated, time: .omitted))
                    LabeledContent("Da", value: Self.duration(since: since))
                }
                if !person.howMet.isEmpty {
                    LabeledContent("Come vi siete conosciuti", value: person.howMet)
                }
                if let avg = person.averageFeeling {
                    LabeledContent("Media", value: String(format: "%.1f / 5", avg))
                }
            }
            Section("Cosa penso di lui/lei") {
                TextField("Scrivi cosa pensi in generale…", text: $person.summary, axis: .vertical)
                    .lineLimit(3...12)
            }
            if !person.entries.isEmpty {
                Section("Andamento") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(person.entries.sorted { $0.date < $1.date }) { e in
                                Text(PeopleVault.feelings[max(0, min(4, e.feeling - 1))].emoji)
                            }
                        }
                    }
                }
            }
            Section("Note") {
                Button {
                    newEntry = PeopleEntry(date: Date(), feeling: 3, text: "")
                } label: {
                    Label("Nuova nota", systemImage: "square.and.pencil")
                }
                .tint(StrandPalette.accent)
                ForEach(person.entries.sorted { $0.date > $1.date }) { e in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(PeopleVault.feelings[max(0, min(4, e.feeling - 1))].emoji)
                            Text(e.date.formatted(date: .abbreviated, time: .shortened))
                                .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        }
                        if !e.text.isEmpty {
                            Text(e.text).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            person.entries.removeAll { $0.id == e.id }
                        } label: { Label("Elimina", systemImage: "trash") }
                    }
                    .onTapGesture { newEntry = e }
                }
            }
            Section {
                Button("Elimina persona", role: .destructive) { confirmDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(person.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Modifica") { editing = true } }
        }
        .sheet(item: $newEntry) { entry in
            EntryEditor(entry: entry) { saved in
                if let i = person.entries.firstIndex(where: { $0.id == saved.id }) {
                    person.entries[i] = saved
                } else {
                    person.entries.append(saved)
                }
            }
        }
        .sheet(isPresented: $editing) {
            PersonEditor(person: person) { person = $0 }
        }
        .confirmationDialog("Eliminare \(person.name) e tutte le sue note?", isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button("Elimina", role: .destructive) { dismiss(); onDelete() }
        }
    }

    static func duration(since: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: since, to: Date())
        let y = c.year ?? 0, m = c.month ?? 0
        if y > 0 { return m > 0 ? "\(y) anni e \(m) mesi" : "\(y) anni" }
        return "\(max(m, 0)) mesi"
    }
}

// MARK: - Editors

private struct PersonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var person: PeoplePerson
    @State private var hasSince: Bool
    let onSave: (PeoplePerson) -> Void

    init(person: PeoplePerson, onSave: @escaping (PeoplePerson) -> Void) {
        _person = State(initialValue: person)
        _hasSince = State(initialValue: person.since != nil)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome", text: $person.name)
                Picker("Rapporto", selection: $person.relation) {
                    ForEach(PeopleVault.relations, id: \.self) { Text($0).tag($0) }
                }
                Toggle("So da quando lo/la conosco", isOn: $hasSince)
                if hasSince {
                    DatePicker("Conosciuto il", selection: Binding(
                        get: { person.since ?? Date() }, set: { person.since = $0 }),
                               displayedComponents: .date)
                }
                TextField("Come vi siete conosciuti", text: $person.howMet, axis: .vertical)
            }
            .navigationTitle(person.name.isEmpty ? "Nuova persona" : person.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        if !hasSince { person.since = nil } else if person.since == nil { person.since = Date() }
                        person.name = person.name.trimmingCharacters(in: .whitespaces)
                        onSave(person)
                        dismiss()
                    }
                    .disabled(person.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: PeopleEntry
    let onSave: (PeopleEntry) -> Void

    init(entry: PeopleEntry, onSave: @escaping (PeopleEntry) -> Void) {
        _entry = State(initialValue: entry)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Quando", selection: $entry.date)
                Section("Come ti sei sentito con lui/lei") {
                    HStack {
                        ForEach(1...5, id: \.self) { v in
                            Button {
                                entry.feeling = v
                            } label: {
                                VStack(spacing: 2) {
                                    Text(PeopleVault.feelings[v - 1].emoji).font(.system(size: 28))
                                    Text(PeopleVault.feelings[v - 1].label).font(StrandFont.caption)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 10)
                                    .fill(entry.feeling == v ? StrandPalette.accent.opacity(0.2) : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Cosa è successo, cosa penso") {
                    TextField("Scrivi qui…", text: $entry.text, axis: .vertical)
                        .lineLimit(4...20)
                }
            }
            .navigationTitle("Nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { onSave(entry); dismiss() }
                }
            }
        }
    }
}
