import AppKit
import SwiftUI
import VLCKit

/// Reproductor integrado: el motor de VLC (VLCKit) dibujando dentro de la ventana de ClaudeFilms.
/// Reproduce lo mismo que VLC (MKV, DTS, subtítulos ASS…) sin salir de la app.
@MainActor
final class EmbeddedPlayer: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let videoView: VLCVideoView = {
        let v = VLCVideoView()
        v.backColor = .black
        v.fillScreen = false
        return v
    }()
    private lazy var player: VLCMediaPlayer = {
        let p = VLCMediaPlayer(videoView: videoView)
        p.delegate = self
        return p
    }()

    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0           // 0…1
    @Published private(set) var elapsed = "0:00"
    @Published private(set) var remaining = ""
    @Published private(set) var audioLabel = ""
    @Published private(set) var subtitleLabel = ""
    @Published private(set) var flash: String?                 // aviso breve («+10 s», «Pausa»…)
    @Published private(set) var controlsVisible = true
    private var hideControlsTask: Task<Void, Never>?

    /// Muestra los controles y los oculta a los 3 s (si la peli está en marcha).
    func pokeControls() {
        if !controlsVisible { controlsVisible = true }
        hideControlsTask?.cancel()
        hideControlsTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled, self.player.isPlaying else { return }
            self.controlsVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    /// Se llama cuando la peli termina o falla.
    var onFinished: ((_ error: Bool) -> Void)?

    private var pendingMedia: VLCMedia?
    private var disableSubtitlesOnStart = false
    private var startPosition: Double?
    private var didApplyStartSettings = false
    private var flashTask: Task<Void, Never>?

    // MARK: - Control

    /// `audioTrack` / `subtitleTrack`: posición de la pista en el archivo (0, 1…); nil = sin subtítulos.
    /// `startAt`: segundo por el que empezar (para «seguir viendo»).
    func play(url: URL, audioTrack: Int?, subtitleTrack: Int?, startAt: Double? = nil) {
        let media = VLCMedia(url: url)
        if let a = audioTrack { media.addOption(":audio-track=\(a)") }
        if let s = subtitleTrack { media.addOption(":sub-track=\(s)") }
        media.addOption(":no-sub-autodetect-file")
        disableSubtitlesOnStart = (subtitleTrack == nil)
        startPosition = startAt
        didApplyStartSettings = false
        position = 0
        elapsed = "0:00"
        remaining = ""
        // VLC necesita que la vista de vídeo ya esté en la ventana para poder pintar; si no, solo
        // se oye el sonido. Se arranca en cuanto la vista esté lista (videoViewReady).
        pendingMedia = media
        if videoView.window != nil { startPending() }
        pokeControls()
    }

    /// La vista de vídeo ya está en la ventana: si había una peli esperando, arranca.
    func videoViewReady() { startPending() }

    private func startPending() {
        guard let media = pendingMedia else { return }
        pendingMedia = nil
        player.media = media
        player.play()
    }

    func togglePause() {
        if player.isPlaying { player.pause(); showFlash("❚❚  Pausa") } else { player.play(); showFlash("▶  Reproducir") }
    }

    func jump(seconds: Int) {
        guard player.isSeekable else { return }
        if seconds >= 0 { player.jumpForward(Int32(seconds)) } else { player.jumpBackward(Int32(-seconds)) }
        showFlash(seconds >= 0 ? "»  +\(Self.short(seconds))" : "«  −\(Self.short(-seconds))")
    }

    func seek(to fraction: Double) {
        guard player.isSeekable else { return }
        player.position = Float(min(max(fraction, 0), 1))
    }

    func stop() {
        pendingMedia = nil
        player.stop()
        isPlaying = false
    }

    /// Segundo actual y duración total (si VLC ya la sabe), para recordar por dónde ibas.
    var currentSeconds: Double { Double(player.time.intValue) / 1000 }
    var lengthSeconds: Double? {
        let ms = player.media?.length.intValue ?? 0
        return ms > 0 ? Double(ms) / 1000 : nil
    }

    // MARK: - Pistas (A / S)

    func cycleAudio() {
        guard let ids = player.audioTrackIndexes as? [NSNumber], ids.count > 1 else { return }
        // El primer elemento es «Desactivar» (-1): solo se recorren las pistas reales.
        let real = ids.map(\.int32Value).filter { $0 >= 0 }
        guard !real.isEmpty else { return }
        let current = player.currentAudioTrackIndex
        let next = real[((real.firstIndex(of: current) ?? -1) + 1) % real.count]
        player.currentAudioTrackIndex = next
        updateTrackLabels()
        showFlash("🔊  " + audioLabel)
    }

    func cycleSubtitle() {
        guard let ids = player.videoSubTitlesIndexes as? [NSNumber], !ids.isEmpty else { return }
        let all = ids.map(\.int32Value)                    // incluye -1 = sin subtítulos
        let current = player.currentVideoSubTitleIndex
        let next = all[((all.firstIndex(of: current) ?? -1) + 1) % all.count]
        player.currentVideoSubTitleIndex = next
        updateTrackLabels()
        showFlash("💬  " + subtitleLabel)
    }

    private func updateTrackLabels() {
        audioLabel = Self.name(for: player.currentAudioTrackIndex, ids: player.audioTrackIndexes, names: player.audioTrackNames)
            ?? "Audio"
        let sub = player.currentVideoSubTitleIndex
        subtitleLabel = sub < 0 ? "Sin subtítulos"
            : (Self.name(for: sub, ids: player.videoSubTitlesIndexes, names: player.videoSubTitlesNames) ?? "Subtítulos")
    }

    private static func name(for id: Int32, ids: [Any]?, names: [Any]?) -> String? {
        guard let ids = ids as? [NSNumber], let names = names as? [String],
              let i = ids.firstIndex(where: { $0.int32Value == id }), i < names.count else { return nil }
        return names[i]
    }

    // MARK: - Avisos en pantalla

    func showFlash(_ text: String) {
        flash = text
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            if !Task.isCancelled { self?.flash = nil }
        }
    }

    private static func short(_ s: Int) -> String { s >= 60 ? "\(s / 60) min" : "\(s) s" }

    /// 3725 s → «1:02:05»
    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - VLCMediaPlayerDelegate

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in self.stateChanged() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in self.timeChanged() }
    }

    private func stateChanged() {
        isPlaying = player.isPlaying
        switch player.state {
        case .playing:
            if !didApplyStartSettings {
                didApplyStartSettings = true
                if disableSubtitlesOnStart { player.currentVideoSubTitleIndex = -1 }
                if let start = startPosition, start > 1 {
                    player.time = VLCTime(int: Int32(start * 1000))
                    showFlash("▶  Continuando desde \(Self.clock(start))")
                }
                updateTrackLabels()
            }
        case .ended:
            onFinished?(false)
        case .error:
            onFinished?(true)
        default:
            break
        }
    }

    private func timeChanged() {
        position = Double(player.position)
        elapsed = player.time.stringValue
        remaining = player.remainingTime?.stringValue ?? ""
        if !isPlaying && player.isPlaying { isPlaying = true }
    }
}

/// Vista contenedora que avisa cuando ya está dentro de una ventana.
final class VideoHostView: NSView {
    var onWindow: (() -> Void)?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { onWindow?() }
    }
}

/// Muestra la VLCVideoView (siempre la misma) dentro de SwiftUI.
struct VLCVideoContainer: NSViewRepresentable {
    let view: VLCVideoView
    var onReady: () -> Void = {}

    func makeNSView(context: Context) -> NSView {
        let host = VideoHostView()
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = [.width, .height]
        view.frame = host.bounds
        host.addSubview(view)
        let ready = onReady
        host.onWindow = { DispatchQueue.main.async { ready() } }
        return host
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        if view.superview !== nsView {
            view.removeFromSuperview()
            view.frame = nsView.bounds
            nsView.addSubview(view)
        }
    }
}
