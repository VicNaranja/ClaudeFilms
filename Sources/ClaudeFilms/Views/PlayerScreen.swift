import SwiftUI

/// Pantalla de reproducción integrada (VLCKit), con controles que se ocultan solos.
struct PlayerScreen: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var player: EmbeddedPlayer

    var body: some View {
        ZStack {
            Color.black
            VLCVideoContainer(view: player.videoView) { player.videoViewReady() }

            if let flash = player.flash {
                Text(flash)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26).padding(.vertical, 12)
                    .background(Capsule().fill(.black.opacity(0.65)))
                    .transition(.opacity)
            }

            if player.controlsVisible {
                controls.transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.25), value: player.controlsVisible)
        .animation(.easeInOut(duration: 0.15), value: player.flash)
        .contentShape(Rectangle())
        .onContinuousHover { _ in player.pokeControls() }
        .onTapGesture { player.togglePause(); player.pokeControls() }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            // Arriba: volver y título
            HStack(spacing: 14) {
                GlassButton(icon: "chevron.left", label: "Volver") { model.stopEmbedded() }
                Text(model.currentMovie?.displayTitle ?? "")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .shadow(color: .black, radius: 6)
                Spacer()
            }
            .padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 40)
            .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))

            Spacer()

            // Abajo: barra de progreso, tiempos, pistas y ayudas
            VStack(spacing: 12) {
                ProgressBar(position: player.position) { player.seek(to: $0); player.pokeControls() }
                    .frame(height: 14)
                HStack(spacing: 18) {
                    Button { player.togglePause(); player.pokeControls() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .frame(width: 34)
                    }
                    .buttonStyle(.plain)
                    Text(player.elapsed).monospacedDigit()
                    Spacer()
                    if !player.audioLabel.isEmpty { Label(player.audioLabel, systemImage: "speaker.wave.2.fill").lineLimit(1) }
                    if !player.subtitleLabel.isEmpty { Label(player.subtitleLabel, systemImage: "captions.bubble.fill").lineLimit(1) }
                    Spacer()
                    Text(player.remaining).monospacedDigit()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))

                HStack(spacing: 20) {
                    KeyHint(keys: ["Espacio"], text: "Pausa")
                    KeyHint(keys: ["←", "→"], text: "10 s")
                    KeyHint(keys: ["↑", "↓"], text: "1 min")
                    KeyHint(keys: ["A"], text: "Audio")
                    KeyHint(keys: ["S"], text: "Subtítulos")
                    KeyHint(keys: ["Esc"], text: "Volver a la ficha")
                }
            }
            .padding(.horizontal, 36).padding(.bottom, 28).padding(.top, 60)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
        }
    }
}

/// Barra de progreso: muestra la posición y salta al hacer clic o arrastrar.
private struct ProgressBar: View {
    let position: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: 5)
                Capsule().fill(Theme.accent).frame(width: max(5, geo.size.width * position), height: 5)
                Circle().fill(.white)
                    .frame(width: 13, height: 13)
                    .offset(x: max(0, geo.size.width * position - 6.5))
                    .shadow(radius: 3)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                onSeek(Double(v.location.x / max(geo.size.width, 1)))
            })
        }
    }
}
