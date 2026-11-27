import SwiftUI

struct GenresView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var searchFocused: Bool

    private var query: String { model.searchText.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let entries = model.genreEntries
        let selected = entries.indices.contains(model.genreIndex) ? entries[model.genreIndex] : nil
        let results = query.isEmpty ? [] : model.searchResults(query)

        GeometryReader { geo in
            // Tarjetas grandes que crecen con la ventana: mínimo ~380 px de ancho, hasta 4 columnas.
            let hPad: CGFloat = max(44, geo.size.width * 0.04)
            let spacing: CGFloat = max(22, geo.size.width * 0.018)
            let cols = max(2, min(4, Int((geo.size.width - hPad * 2 + spacing) / (380 + spacing))))
            let cardW = (geo.size.width - hPad * 2 - spacing * CGFloat(cols - 1)) / CGFloat(cols)
            let cardH = min(max(cardW * 0.72, 190), 420)
            ZStack {
                // Fondo: la sala de cine (si por lo que sea no está, el difuminado de antes).
                if CinemaBackground.image != nil {
                    CinemaBackground()
                } else {
                    BackdropBackground(movie: query.isEmpty ? selected?.samples.first : results.first, blur: 70, dim: 0.65)
                        .animation(.easeInOut(duration: 0.6), value: selected?.id)
                }

                VStack(spacing: 0) {
                    header
                        .padding(.horizontal, hPad)
                        .padding(.top, 34)

                    if model.allMovies.isEmpty {
                        emptyState
                    } else if !query.isEmpty {
                        SearchResultsGrid(results: results, query: query, hPad: hPad, width: geo.size.width)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols), spacing: spacing) {
                                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                                        GenreCard(entry: entry, selected: i == model.genreIndex, height: cardH)
                                            .id(entry.id)
                                            .onTapGesture {
                                                model.genreIndex = i
                                                model.openGenre(entry)
                                            }
                                    }
                                }
                                .padding(.horizontal, hPad)
                                .padding(.vertical, 30)
                                // Si caben todas, quedan centradas en vertical (p. ej. a pantalla completa).
                                .frame(minHeight: max(0, geo.size.height - 170), alignment: .center)
                            }
                            .onChange(of: model.genreIndex) { _, new in
                                guard entries.indices.contains(new) else { return }
                                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(entries[new].id, anchor: .center) }
                            }
                        }
                    }

                    HStack(spacing: 22) {
                        if query.isEmpty {
                            KeyHint(keys: ["←", "→", "↑", "↓"], text: "Moverse")
                            KeyHint(keys: ["Enter"], text: "Abrir género")
                        } else {
                            KeyHint(keys: ["←", "→", "↑", "↓"], text: "Moverse")
                            KeyHint(keys: ["Enter"], text: "Abrir peli")
                            KeyHint(keys: ["Tab"], text: "Buscador")
                            KeyHint(keys: ["Esc"], text: "Borrar búsqueda")
                        }
                        KeyHint(keys: ["cmd", "F"], text: "Buscar")
                        if model.isFullScreen && query.isEmpty {
                            KeyHint(keys: ["Esc"], text: "Salir de pantalla completa")
                        } else {
                            KeyHint(keys: ["ctrl", "cmd", "F"], text: "Pantalla completa")
                        }
                    }
                    .padding(.bottom, 18)
                }
            }
            .onAppear { model.genreColumns = cols }
            .onChange(of: cols) { _, c in model.genreColumns = c }
            .onChange(of: model.searchFocusRequest) { _, _ in searchFocused = true }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Logo(size: 34)
                Text(subtitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 20)
            searchField
            let toReview = model.allMovies.filter { $0.info == nil }.count
            if toReview > 0 && model.hasKey {
                GlassButton(icon: "checklist", label: "Revisar \(toReview) pendientes") { model.startReview() }
                    .disabled(model.busy)
            }
            GlassButton(icon: model.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                model.toggleFullScreen()
            }
            .help(model.isFullScreen ? "Salir de pantalla completa (ctrl + cmd + F, o doble clic arriba)" : "Pantalla completa (ctrl + cmd + F, o doble clic en la barra de título)")
            GlassButton(icon: "gearshape.fill") { model.showSettings = true }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(searchFocused ? 0.9 : 0.55))
            TextField("Buscar película, actor, director, año…", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
                .onSubmit { model.openSelectedSearchResult() }
                .onExitCommand { model.searchText = ""; searchFocused = false }
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
                .help("Borrar búsqueda")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minWidth: 220, idealWidth: 360, maxWidth: 420)
        .background(Capsule().fill(.white.opacity(searchFocused ? 0.16 : 0.10)))
        .overlay(Capsule().stroke(searchFocused ? Theme.accent.opacity(0.8) : .white.opacity(0.15), lineWidth: searchFocused ? 1.5 : 1))
        .animation(.easeInOut(duration: 0.15), value: searchFocused)
    }

    private var subtitle: String {
        let n = model.allMovies.count
        let unidentified = model.allMovies.filter { $0.info == nil }.count
        var s = "\(n) películas"
        if unidentified > 0 && n > 0 { s += " · \(unidentified) sin identificar" }
        if !model.hasKey { s += " · falta la clave de TMDB" }
        return s
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 60, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text(model.busy ? "Buscando películas…" : "Todavía no hay películas")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
            if !model.busy {
                Button("Buscar en la carpeta") { model.refreshLibrary() }
                    .controlSize(.large)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// Muro de carátulas con los resultados de la búsqueda.
struct SearchResultsGrid: View {
    @EnvironmentObject var model: AppModel
    let results: [Movie]
    let query: String
    let hPad: CGFloat
    let width: CGFloat

    private static let minCell: CGFloat = 150
    private static let spacing: CGFloat = 22

    /// Columnas que pondrá la rejilla (para que ↑ ↓ salten una fila entera).
    private var columns: Int {
        max(1, Int((width - hPad * 2 + Self.spacing) / (Self.minCell + Self.spacing)))
    }

    var body: some View {
        if results.isEmpty {
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 50, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                Text("No hay ninguna peli que coincida con «\(query)»")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Text("Busca por título (en español o el original), carpeta, año, director o actores.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            let selected = min(model.searchSelection, results.count - 1)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("\(results.count) \(results.count == 1 ? "película" : "películas")")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                            .id("arriba")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.minCell, maximum: 210), spacing: Self.spacing)],
                                  spacing: 26) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, movie in
                                SearchResultCell(movie: movie, isSelected: i == selected)
                                    .id(movie.id)
                                    .onTapGesture { model.openSearchResult(movie) }
                            }
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.vertical, 26)
                }
                .onAppear {
                    model.searchColumns = columns
                    // Al volver de una ficha, centrada en la que abriste; si no, desde arriba.
                    if selected > 0 { proxy.scrollTo(results[selected].id, anchor: .center) }
                    else { proxy.scrollTo("arriba", anchor: .top) }
                }
                .onChange(of: columns) { _, c in model.searchColumns = c }
                // Nueva búsqueda: resultados desde arriba.
                .onChange(of: query) { _, _ in proxy.scrollTo("arriba", anchor: .top) }
                // Al moverte con las flechas, la seleccionada siempre a la vista.
                .onChange(of: model.searchSelection) { _, new in
                    guard results.indices.contains(new) else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if new < columns { proxy.scrollTo("arriba", anchor: .top) }
                        else { proxy.scrollTo(results[new].id, anchor: .center) }
                    }
                }
            }
        }
    }
}

struct SearchResultCell: View {
    let movie: Movie
    var isSelected = false
    @State private var hover = false

    var body: some View {
        let highlight = hover || isSelected
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay { PosterImage(movie: movie, cornerRadius: 10) }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(highlight ? Theme.accent : .white.opacity(0.1), lineWidth: highlight ? 2 : 1))
                // Sombra solo en la carátula señalada o la última abierta (150 sombras a la vez pesan en 4K).
                .shadow(color: highlight ? Theme.accent.opacity(0.35) : .clear, radius: highlight ? 16 : 0, y: highlight ? 5 : 0)
                .scaleEffect(highlight ? 1.04 : 1)
            Text(movie.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            HStack(spacing: 6) {
                if let y = movie.displayYear { Text(String(y)) }
                if let e = movie.edition { Text("· \(e)") }
            }
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.55))
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

struct GenreCard: View {
    let entry: GenreEntry
    let selected: Bool
    var height: CGFloat = 220

    var body: some View {
        // Todo se escala con el alto de la tarjeta.
        let posterH: CGFloat = height * 0.64
        let posterW: CGFloat = posterH * 2 / 3
        let spread: CGFloat = posterW * (selected ? 0.48 : 0.40)
        let pad: CGFloat = max(18, height * 0.09)
        let radius: CGFloat = max(18, height * 0.08)

        ZStack(alignment: .bottomLeading) {
            // Semitransparente para que se vea la sala de cine detrás; la seleccionada, más sólida.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.black.opacity(0.25))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.gradient(for: entry.name))
                .opacity(selected ? 0.8 : 0.55)

            // Carátulas en abanico, en la parte derecha de la tarjeta
            GeometryReader { geo in
                ZStack {
                    ForEach(Array(entry.samples.enumerated().reversed()), id: \.element.id) { i, movie in
                        let pos: CGFloat = CGFloat(i) - CGFloat(entry.samples.count - 1) / 2
                        let angle: Double = Double(pos) * (selected ? 11 : 8)
                        PosterImage(movie: movie, cornerRadius: posterW * 0.08)
                            .frame(width: posterW, height: posterH)
                            .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                            .rotationEffect(.degrees(angle))
                            .offset(x: pos * spread, y: abs(pos) * posterH * 0.06)
                            .zIndex(Double(-abs(pos)))
                    }
                }
                .position(x: geo.size.width - posterW * 0.5 - spread - height * 0.12, y: geo.size.height * 0.50)
            }
            .opacity(entry.samples.isEmpty ? 0 : 1)

            // Sombra a la izquierda para que el texto se lea siempre
            LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0.0)], startPoint: .leading, endPoint: .center)

            VStack(alignment: .leading, spacing: height * 0.03) {
                Image(systemName: Theme.icon(for: entry.filter))
                    .font(.system(size: max(22, height * 0.10), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(entry.name)
                    .font(.system(size: max(24, height * 0.115), weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(entry.count) \(entry.count == 1 ? "película" : "películas")")
                    .font(.system(size: max(13, height * 0.055), weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, height * 0.5)   // deja libre la zona de las carátulas
            .padding(pad)
            .shadow(color: .black.opacity(0.6), radius: 6)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(selected ? Theme.accent : .white.opacity(0.08), lineWidth: selected ? 3 : 1)
        )
        // Sin sombra en las normales (se vería a través de la transparencia); brillo ámbar en la elegida.
        .shadow(color: selected ? Theme.accent.opacity(0.45) : .clear, radius: selected ? 22 : 0, y: selected ? 6 : 0)
        .scaleEffect(selected ? 1.04 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
        .contentShape(Rectangle())
    }
}
