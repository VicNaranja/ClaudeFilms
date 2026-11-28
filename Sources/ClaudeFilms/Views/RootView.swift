import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.background.ignoresSafeArea()

            Group {
                switch model.screen {
                case .welcome:
                    WelcomeView().onAppear { model.screenAppeared(.welcome) }.transition(.opacity)
                case .genres:
                    GenresView().onAppear { model.screenAppeared(.genres) }.transition(.opacity)
                case .carousel:
                    CarouselView().onAppear { model.screenAppeared(.carousel) }.transition(.opacity.combined(with: .scale(scale: 1.03)))
                case .detail:
                    DetailView().onAppear { model.screenAppeared(.detail) }.transition(.opacity)
                case .player:
                    PlayerScreen(player: model.embedded).onAppear { model.screenAppeared(.player) }.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .id(model.uiRefresh)          // al volver de VLC se reconstruye la pantalla actual

            StatusBar()
                .padding(.bottom, 58)
                .animation(.easeInOut, value: model.statusText)
        }
        .frame(minWidth: 980, minHeight: 660)
        .background(WindowAccessor { model.attachWindow($0) })
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .sheet(isPresented: $model.showSettings) {
            SettingsView().environmentObject(model)
        }
        .sheet(item: $model.fixMovie) { movie in
            FixMatchView(movie: movie).environmentObject(model)
        }
        .sheet(item: $model.editTitleMovie) { movie in
            EditTitleView(movie: movie).environmentObject(model)
        }
        .alert(item: $model.alert) { a in
            if a.offersConnect {
                return Alert(
                    title: Text(a.title),
                    message: Text(a.message),
                    primaryButton: .default(Text("Conectar NAS")) { model.connectNAS() },
                    secondaryButton: .cancel(Text("Cerrar"))
                )
            }
            return Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("Vale")))
        }
    }
}

/// Botón redondo translúcido para las barras superiores.
struct GlassButton: View {
    let icon: String
    var label: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                if let label { Text(label) }
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, label == nil ? 10 : 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(.white.opacity(0.10)))
            .overlay(Capsule().stroke(.white.opacity(0.15)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
