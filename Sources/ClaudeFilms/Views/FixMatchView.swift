import SwiftUI

/// Hoja para identificar o corregir a mano una película.
/// En modo «Revisar pendientes» va pasando de una peli a la siguiente.
struct FixMatchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let movie: Movie

    @State private var query: String
    @State private var yearText: String
    @State private var results: [TMDBSearchResult] = []
    @State private var searching = false
    @State private var applyingID: Int?
    @State private var message: String?

    init(movie: Movie) {
        self.movie = movie
        _query = State(initialValue: movie.guessedTitle)
        _yearText = State(initialValue: movie.guessedYear.map(String.init) ?? "")
    }

    private var reviewing: Bool { model.isReviewing }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Cabecera: tu carátula + nombre del archivo + motivo de la duda
            HStack(alignment: .top, spacing: 14) {
                PosterImage(movie: movie, cornerRadius: 6)
                    .frame(width: 64, height: 96)
                VStack(alignment: .leading, spacing: 5) {
                    if reviewing {
                        Text("Revisando \(model.reviewTotal - model.reviewQueue.count + 1) de \(model.reviewTotal)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(movie.info == nil ? "Identificar película" : "Corregir película")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                    Text(movie.relativePath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle)
                    if let note = movie.lookupNote {
                        Label(note, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                    }
                }
                Spacer()
                if reviewing {
                    VStack(alignment: .trailing, spacing: 8) {
                        Button("Saltar") { model.advanceReview() }
                        Button("Terminar") { model.endReview() }.keyboardShortcut(.cancelAction)
                    }
                } else {
                    Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }

            HStack {
                TextField("Título", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(search)
                TextField("Año", text: $yearText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onSubmit(search)
                Button("Buscar", action: search)
                    .keyboardShortcut(.defaultAction)
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
            }

            if let message {
                Text(message).font(.system(size: 13)).foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(results) { r in row(r) }
                }
            }
            .overlay {
                if searching { ProgressView() }
            }
        }
        .padding(24)
        .frame(width: 700, height: 640)
        .onAppear {
            if model.hasKey { search() } else { message = "Primero añade tu clave de TMDB en Ajustes." }
        }
    }

    private func row(_ r: TMDBSearchResult) -> some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: r.poster_path.map { TMDBClient.imageURL($0, size: "w154") }) { img in
                img.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.white.opacity(0.08)).overlay(Image(systemName: "film").foregroundStyle(.secondary))
            }
            .frame(width: 60, height: 90)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(r.title + (r.year.map { " (\($0))" } ?? ""))
                    .font(.system(size: 15, weight: .semibold))
                if let o = r.original_title, o != r.title {
                    Text(o).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Text(r.overview ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer()
            Button {
                apply(r)
            } label: {
                if applyingID == r.id { ProgressView().controlSize(.small) } else { Text("Es esta") }
            }
            .disabled(applyingID != nil)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(r.id == movie.info?.tmdbID ? 0.12 : 0.04)))
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        message = nil
        Task {
            do {
                var found = try await model.searchTMDB(q, year: Int(yearText))
                if found.isEmpty, Int(yearText) != nil { found = try await model.searchTMDB(q, year: nil) }
                results = found
                if found.isEmpty { message = "No hay resultados. Prueba con otro título (en español o en inglés) o quita el año." }
            } catch {
                message = error.localizedDescription
            }
            searching = false
        }
    }

    private func apply(_ r: TMDBSearchResult) {
        applyingID = r.id
        Task {
            do {
                try await model.applyMatch(movie, tmdbID: r.id)
                if reviewing { model.advanceReview() } else { dismiss() }
            } catch {
                message = error.localizedDescription
                applyingID = nil
            }
        }
    }
}
