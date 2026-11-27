import SwiftUI

/// Ventana para poner a mano el título de una película (o volver al de TMDB / al de tu carpeta).
struct EditTitleView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let movie: Movie
    @State private var text: String

    init(movie: Movie) {
        self.movie = movie
        _text = State(initialValue: movie.displayTitle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Título de la película")
                .font(.system(size: 22, weight: .heavy, design: .rounded))

            TextField("Título", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 15))
                .onSubmit(save)

            VStack(alignment: .leading, spacing: 8) {
                Text("O elige uno con un clic:")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                if let tmdb = movie.info?.title {
                    choice(icon: "globe", label: "El de TMDB", value: tmdb)
                }
                choice(icon: "folder", label: "El de tu carpeta", value: movie.guessedTitle)
            }

            Text("El título que pongas aquí se queda fijo: no lo cambian ni «Actualizar» ni «Volver a descargar todo».")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                if movie.customTitle != nil {
                    Button("Quitar mi título") {
                        model.setCustomTitle(movie, nil)
                        dismiss()
                    }
                    .help("Vuelve a usar el título según Ajustes → Títulos")
                }
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Guardar", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 540)
    }

    private func choice(icon: String, label: String, value: String) -> some View {
        Button {
            text = value
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 16)
                Text(label + ":").foregroundStyle(.secondary)
                Text("«\(value)»").fontWeight(.semibold)
                Spacer()
                if text == value { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(text == value ? 0.12 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func save() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        model.setCustomTitle(movie, t)
        dismiss()
    }
}
