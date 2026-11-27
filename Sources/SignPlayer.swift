import AVFoundation
import SwiftUI

@MainActor
final class SignPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var current: Clip?
    @Published private(set) var upcoming: [Clip] = []
    @Published private(set) var isRepeating = false
    @Published var speed: Double = 1.5
    @Published var loop = true { didSet { if !loop && isRepeating { stop() } } }

    private var session: [Clip] = []
    private var busy = false
    private var waitTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init() {
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = false
        player.preventsDisplaySleepDuringVideoPlayback = true
    }

    /// Hängt Gebärden hinten an (Live-Sprache). Eine laufende Wiederholung wird sofort abgebrochen.
    func enqueue(_ clips: [Clip]) {
        guard !clips.isEmpty else { return }
        if isRepeating { halt() }
        if !busy { session = [] }
        session += clips
        upcoming += clips
        if !busy { advance() }
    }

    /// Ersetzt alles (Baustein oder getippter Text).
    func replace(_ clips: [Clip]) {
        halt()
        enqueue(clips)
    }

    func stop() {
        halt()
        current = nil
    }

    private func halt() {
        waitTask?.cancel()
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        session = []
        upcoming = []
        isRepeating = false
        busy = false
    }

    /// Holt auf, wenn die Sprache schneller ist als die Videos.
    private var effectiveRate: Float {
        Float(min(2.5, speed + 0.15 * Double(max(0, upcoming.count - 3))))
    }

    private func clearObservers() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
    }

    private func advance() {
        waitTask?.cancel()
        clearObservers()
        guard !upcoming.isEmpty else {
            if loop && !session.isEmpty {
                isRepeating = true
                busy = true
                waitTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(700))
                    guard let self, !Task.isCancelled, self.isRepeating else { return }
                    self.upcoming = self.session
                    self.advance()
                }
            } else {
                busy = false
                isRepeating = false
            }
            return
        }
        busy = true
        let clip = upcoming.removeFirst()
        current = clip
        if let id = clip.sign, let url = Bundle.main.url(forResource: id, withExtension: "mp4", subdirectory: "Signs") {
            let item = AVPlayerItem(url: url)
            for name in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.advance() }
                })
            }
            player.replaceCurrentItem(with: item)
            player.playImmediately(atRate: effectiveRate)
            // Sicherung, falls ein Video hängt
            let rate = Double(effectiveRate)
            waitTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(9 / rate))
                guard let self, !Task.isCancelled, self.current == clip else { return }
                self.advance()
            }
        } else {
            player.replaceCurrentItem(with: nil)
            let ms = Int(1100 / Double(effectiveRate))
            waitTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(ms))
                guard let self, !Task.isCancelled else { return }
                self.advance()
            }
        }
    }
}

struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {}
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
