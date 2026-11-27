import AVFoundation
import Speech

/// Gibt Audiopuffer threadsicher an die aktuelle Erkennungsanfrage weiter.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = r; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); request?.append(buffer); lock.unlock()
    }
}

@MainActor
final class LiveSpeech: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published private(set) var status = ""

    /// Neue, stabile Wörter
    var onWords: (([String]) -> Void)?
    /// Sprechpause: zurückgehaltene Wörter jetzt ausgeben
    var onPause: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var committed = 0
    private var lastWords: [String] = []
    private var heardSomething = false
    private var failures = 0
    private var silenceTask: Task<Void, Never>?

    func toggle() {
        if isListening { stop() } else { Task { await start() } }
    }

    func start() async {
        let auth = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard auth == .authorized else {
            status = "Spracherkennung ist nicht erlaubt. Einstellungen > Gebärden > Spracherkennung."
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            status = "Mikrofon ist nicht erlaubt. Einstellungen > Gebärden > Mikrofon."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            status = "Deutsche Spracherkennung ist gerade nicht verfügbar."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            Self.installTap(on: engine.inputNode, box: box)
            engine.prepare()
            try engine.start()
        } catch {
            status = "Mikrofon konnte nicht starten: \(error.localizedDescription)"
            return
        }
        isListening = true
        failures = 0
        status = recognizer.supportsOnDeviceRecognition ? "Hört zu · Erkennung auf dem iPhone, nichts verlässt das Gerät" : "Hört zu · Erkennung über Apple-Server"
        startTask()
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        generation += 1
        silenceTask?.cancel()
        flush()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        box.set(nil)
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = ""
    }

    nonisolated private static func installTap(on node: AVAudioInputNode, box: RequestBox) {
        node.removeTap(onBus: 0)
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.append(buffer)
        }
    }

    nonisolated private static func makeTask(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                             handler: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }

    private func startTask() {
        guard let recognizer, isListening else { return }
        generation += 1
        let gen = generation
        committed = 0
        lastWords = []
        heardSomething = false
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request?.endAudio()
        task?.cancel()
        request = req
        box.set(req)
        task = Self.makeTask(recognizer, req) { [weak self] text, final, failed in
            Task { @MainActor in self?.handle(gen, text, final, failed) }
        }
    }

    private func handle(_ gen: Int, _ text: String?, _ final: Bool, _ failed: Bool) {
        guard gen == generation else { return }
        if let text, !text.isEmpty {
            heardSomething = true
            failures = 0
            transcript = String(text.suffix(160))
            let words = Lexicon.tokens(text)
            // Ein Wort gilt als stabil, wenn es in zwei Zwischenergebnissen gleich bleibt und nicht das letzte ist.
            var common = 0
            while common < min(words.count, lastWords.count) && words[common] == lastWords[common] { common += 1 }
            let stable = final ? words.count : min(common, words.count - 1)
            if stable > committed {
                onWords?(Array(words[committed..<stable]))
                committed = stable
            }
            lastWords = words
            silenceTask?.cancel()
            if !final {
                silenceTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(800))
                    guard let self, !Task.isCancelled, gen == self.generation else { return }
                    self.flush()
                }
            }
        }
        guard final || failed else { return }
        flush()
        guard isListening else { return }
        if failed && !heardSomething {
            failures += 1
            if failures > 5 {
                stop()
                status = "Spracherkennung bricht immer wieder ab. Bitte erneut starten."
                return
            }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                self?.startTask()
            }
        } else {
            startTask()
        }
    }

    private func flush() {
        if committed < lastWords.count {
            onWords?(Array(lastWords[committed...]))
            committed = lastWords.count
        }
        onPause?()
    }
}
