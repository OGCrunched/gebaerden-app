import SwiftUI

struct StageView: View {
    @ObservedObject var player: SignPlayer
    let lex: Lexicon

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.black
                PlayerView(player: player.player)
                if let c = player.current, c.sign == nil {
                    card(c.label, c.note)
                } else if player.current == nil {
                    card("Bereit", "\(lex.signCount) Gebärden offline. Zuhören starten oder Baustein antippen.")
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .frame(maxHeight: 270)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(player.current?.label.uppercased() ?? " ")
                    .font(.system(size: 34, weight: .heavy))
                    .fontWidth(.condensed)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let n = player.current?.note, !n.isEmpty {
                    Text(n).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if player.isRepeating {
                    Label("Wiederholung", systemImage: "repeat").font(.caption).foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if player.upcoming.isEmpty {
                        Text("Als Nächstes: nichts").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(player.upcoming.prefix(14)) { c in
                        Text(c.label.uppercased())
                            .font(.system(size: 14, weight: .semibold)).fontWidth(.condensed)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(.separator)))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 28)

            credit
        }
    }

    @ViewBuilder private var credit: some View {
        if let id = player.current?.sign, let e = lex.entries[id], e.credit < lex.credits.count {
            let c = lex.credits[e.credit]
            HStack(spacing: 4) {
                Text("Video:")
                if let url = URL(string: e.href), e.href.hasPrefix("http") {
                    Link(c.holder, destination: url).lineLimit(1)
                } else {
                    Text(c.holder).lineLimit(1)
                }
                Text("· CC \(c.license.replacingOccurrences(of: "/", with: " ").uppercased())").lineLimit(1)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        } else {
            Text(" ").font(.caption2)
        }
    }

    private func card(_ big: String, _ small: String) -> some View {
        VStack(spacing: 8) {
            Text(big.uppercased())
                .font(.system(size: 44, weight: .heavy)).fontWidth(.condensed)
                .minimumScaleFactor(0.4).lineLimit(2)
            Text(small).font(.subheadline).opacity(0.75)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

struct LiveBar: View {
    @ObservedObject var speech: LiveSpeech

    var body: some View {
        HStack(spacing: 12) {
            Button { speech.toggle() } label: {
                Image(systemName: speech.isListening ? "stop.fill" : "mic.fill")
                    .font(.title2.weight(.semibold))
                    .frame(width: 60, height: 60)
                    .background(speech.isListening ? Color.red : Color.teal, in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(speech.isListening ? "Zuhören beenden" : "Zuhören starten")

            VStack(alignment: .leading, spacing: 3) {
                Text(speech.isListening ? (speech.transcript.isEmpty ? "Sprich jetzt …" : speech.transcript) : "Mikrofon antippen und sprechen")
                    .font(.callout)
                    .lineLimit(2, reservesSpace: true)
                    .truncationMode(.head)
                if !speech.status.isEmpty {
                    Text(speech.status).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct PlaybackSettings: View {
    @ObservedObject var player: SignPlayer
    @Binding var spell: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WIEDERGABE").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack {
                Picker("Tempo", selection: $player.speed) {
                    Text("1×").tag(1.0)
                    Text("1,5×").tag(1.5)
                    Text("2×").tag(2.0)
                }
                .pickerStyle(.segmented)
                Button("Stopp", systemImage: "stop.circle") { player.stop() }
                    .buttonStyle(.bordered)
            }
            Toggle("Wiederholen, bis etwas Neues kommt", isOn: $player.loop)
            Toggle("Unbekannte Wörter buchstabieren", isOn: $spell)
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing
            rowH = max(rowH, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

struct LicenseView: View {
    let lex: Lexicon
    private let counts: [Int: Int]

    init(lex: Lexicon) {
        self.lex = lex
        var c: [Int: Int] = [:]
        for e in lex.entries.values { c[e.credit, default: 0] += 1 }
        counts = c
    }

    var body: some View {
        List {
            Section("Quelle") {
                Text("Alle Gebärdenvideos stammen aus SignDict, dem offenen Wörterbuch der Deutschen Gebärdensprache, und stehen unter Creative-Commons-Lizenzen.")
                if let url = URL(string: "https://signdict.org") { Link("signdict.org", destination: url) }
            }
            Section("Bearbeitung") {
                Text("Die Videos wurden gekürzt (Ruhephasen am Anfang und Ende entfernt), verkleinert und ohne Ton gespeichert. Die bearbeiteten Fassungen stehen unter derselben Lizenz wie das jeweilige Original. Nutzung nur nicht kommerziell.")
            }
            Section("Urheber (\(lex.credits.count))") {
                ForEach(lex.credits.sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.holder)
                        HStack {
                            if let url = URL(string: "https://creativecommons.org/licenses/\(c.license)/") {
                                Link("CC \(c.license.replacingOccurrences(of: "/", with: " ").uppercased())", destination: url)
                            }
                            Text("· \(counts[c.id] ?? 0) Videos").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Quellen und Lizenzen")
    }
}
