import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var folder: URL?
    @State private var key = ""
    @State private var checking = false
    @State private var keyError: String?

    var body: some View {
        ZStack {
            RadialGradient(colors: [Theme.accent2.opacity(0.25), Theme.background], center: .top, startRadius: 0, endRadius: 700)
                .ignoresSafeArea()

            VStack(spacing: 34) {
                VStack(spacing: 10) {
                    Logo(size: 54)
                    Text("Tu videoclub en casa")
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                }

                VStack(alignment: .leading, spacing: 22) {
                    step(number: 1, title: "Carpeta de películas",
                         subtitle: "Elige la carpeta donde están tus pelis (por ejemplo, Pelis en el NAS).") {
                        HStack {
                            Text(folder?.path ?? "Ninguna carpeta elegida")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(folder == nil ? .white.opacity(0.4) : .white)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Elegir…") { if let url = model.pickFolder() { folder = url } }
                        }
                    }

                    step(number: 2, title: "Clave de TMDB (opcional ahora)",
                         subtitle: "Sirve para descargar carátulas, sinopsis y géneros. Puedes añadirla más tarde en Ajustes.") {
                        VStack(alignment: .leading, spacing: 6) {
                            SecureField("Pega aquí tu clave de API o token de lectura", text: $key)
                                .textFieldStyle(.roundedBorder)
                            HStack {
                                Link("¿Dónde la consigo?", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                                    .font(.system(size: 12))
                                if let keyError {
                                    Text(keyError).font(.system(size: 12)).foregroundStyle(Theme.accent2)
                                }
                            }
                        }
                    }
                }
                .padding(28)
                .frame(width: 620)
                .background(RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.1)))

                Button(action: start) {
                    HStack {
                        if checking { ProgressView().controlSize(.small) }
                        Text("Empezar").font(.system(size: 17, weight: .bold, design: .rounded))
                        Image(systemName: "arrow.right")
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 34).padding(.vertical, 12)
                    .background(Capsule().fill(folder == nil ? Color.gray : Theme.accent))
                    .shadow(color: Theme.accent.opacity(folder == nil ? 0 : 0.5), radius: 16)
                }
                .buttonStyle(.plain)
                .disabled(folder == nil || checking)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func step<Content: View>(number: Int, title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(number)")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.accent))
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                content()
            }
        }
    }

    private func start() {
        guard let folder else { return }
        Task {
            if !key.trimmingCharacters(in: .whitespaces).isEmpty {
                checking = true
                let ok = await model.saveKey(key)
                checking = false
                if !ok {
                    keyError = "Esa clave no funciona. Revísala o déjala vacía por ahora."
                    return
                }
            }
            model.setRoot(folder)
            withAnimation { model.screen = .genres }
            model.refreshLibrary()
        }
    }
}
