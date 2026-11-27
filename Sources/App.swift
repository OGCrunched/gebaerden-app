import SwiftUI

@main
struct GebaerdenApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let lex = Lexicon()
    let player = SignPlayer()
    let speech = LiveSpeech()
    @Published var spell = false
    @Published var own: [String] = [] { didSet { saveOwn() } }

    private var pending: [String] = []
    private var lastSent: String?

    init() {
        if let data = UserDefaults.standard.data(forKey: "eigeneBausteine"),
           let list = try? JSONDecoder().decode([String].self, from: data) { own = list }
        speech.onWords = { [weak self] words in self?.feed(words, final: false) }
        speech.onPause = { [weak self] in self?.feed([], final: true) }
    }

    /// Live-Sprache: Wörter kommen einzeln an und werden angehängt.
    private func feed(_ words: [String], final: Bool) {
        pending += words
        let n = pending.count - (final ? 0 : lex.holdCount(pending))
        guard n > 0 else { return }
        let chunk = Array(pending[..<n])
        pending.removeFirst(n)
        player.enqueue(lex.translate(chunk, previous: lastSent, spell: spell))
        lastSent = final ? nil : chunk.last
    }

    /// Baustein oder getippter Text: ersetzt, was gerade läuft.
    func say(_ text: String) {
        player.replace(lex.translate(Lexicon.tokens(text), previous: nil, spell: spell))
    }

    func addOwn(_ raw: String) -> String {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return "" }
        if !own.contains(text) { own.append(text) }
        let missing = lex.missingWords(text)
        return missing.isEmpty ? "Gespeichert. Alle Wörter haben eine Gebärde." : "Gespeichert. Ohne Gebärde, erscheint als Text: " + missing.joined(separator: ", ")
    }

    private func saveOwn() {
        if let data = try? JSONEncoder().encode(own) { UserDefaults.standard.set(data, forKey: "eigeneBausteine") }
    }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var tab = 1
    @State private var typed = ""
    @State private var newChip = ""
    @State private var note = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                StageView(player: model.player, lex: model.lex)
                    .padding(.horizontal)
                    .padding(.top, 4)
                LiveBar(speech: model.speech)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        tabs
                        chips
                        addOwn
                        typeText
                        PlaybackSettings(player: model.player, spell: $model.spell)
                        Text("Wort für Wort in deutscher Reihenfolge, keine vollständige DGS-Grammatik. Videos von SignDict.org, Creative Commons, nicht kommerziell.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Gebärden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Quellen") { LicenseView(lex: model.lex) }
                }
            }
        }
        .tint(.teal)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if model.own.isEmpty == false { tab = 0 }
        }
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    tabButton(0, model.own.isEmpty ? "Eigene" : "Eigene (\(model.own.count))")
                    ForEach(Array(model.lex.categories.enumerated()), id: \.offset) { i, c in
                        tabButton(i + 1, c.title)
                    }
                }
            }
            .onChange(of: tab) { _, t in withAnimation { proxy.scrollTo(t, anchor: .center) } }
        }
    }

    private func tabButton(_ i: Int, _ title: String) -> some View {
        Button(title) { tab = i }
            .font(.subheadline.weight(tab == i ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tab == i ? Color.teal : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(tab == i ? Color.white : Color.primary)
            .id(i)
    }

    @ViewBuilder private var chips: some View {
        if tab == 0 {
            if model.own.isEmpty {
                Text("Noch keine eigenen Bausteine. Unten eingeben und hinzufügen.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                FlowLayout {
                    ForEach(model.own, id: \.self) { text in
                        chipButton(text, say: text)
                            .contextMenu {
                                Button("Löschen", systemImage: "trash", role: .destructive) { model.own.removeAll { $0 == text } }
                            }
                    }
                }
                Text("Lange drücken zum Löschen.").font(.caption).foregroundStyle(.secondary)
            }
        } else if tab - 1 < model.lex.categories.count {
            FlowLayout {
                ForEach(model.lex.categories[tab - 1].chips, id: \.self) { c in chipButton(c.label, say: c.say) }
            }
        }
    }

    private func chipButton(_ label: String, say: String) -> some View {
        Button { model.say(say) } label: {
            Text(label)
                .font(.body.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .overlay(Capsule().stroke(Color.teal, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.teal)
    }

    private var addOwn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Eigenen Baustein eingeben", text: $newChip)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button("Hinzufügen", action: add)
                    .buttonStyle(.bordered)
                    .disabled(newChip.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func add() {
        note = model.addOwn(newChip)
        if !note.isEmpty { newChip = ""; tab = 0 }
    }

    private var typeText: some View {
        HStack(alignment: .bottom) {
            TextField("Text eintippen", text: $typed, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
            Button("Gebärden") {
                model.say(typed)
                focused = false
            }
            .buttonStyle(.borderedProminent)
            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}
