import SwiftUI
import AppKit

struct DetailView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let _ = KeyLog.write("[body] ficha")
        if let movie = model.currentMovie {
            GeometryReader { geo in
                let posterW = min(geo.size.width * 0.24, geo.size.height * 0.42, 360)
                ZStack(alignment: .topLeading) {
                    backdrop(movie)

                    HStack(alignment: .top, spacing: 46) {
                        VStack(spacing: 14) {
                            PosterImage(movie: movie, cornerRadius: 14)
                                .frame(width: posterW, height: posterW * 1.5)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
                                .shadow(color: .black.opacity(0.7), radius: 30, y: 16)
                                .animation(.easeInOut(duration: 0.25), value: movie.posterPath)
                            if movie.hasBothCovers {
                                coverPicker(movie)
                                    .frame(width: min(posterW, 260))
                            }
                        }

                        info(movie)
                            .frame(maxWidth: 720, alignment: .leading)
                    }
                    .padding(.horizontal, 64)
                    .padding(.vertical, 90)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                    .id(movie.id)
                    .transition(.opacity)

                    HStack {
                        GlassButton(icon: "chevron.left", label: "Volver") { model.goBack() }
                        Spacer()
                        Text("\(model.carouselIndex + 1) / \(model.carouselMovies.count)")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 36)
                    .padding(.top, 30)

                    VStack {
                        Spacer()
                        HStack(spacing: 22) {
                            KeyHint(keys: ["Enter"], text: "Reproducir")
                            KeyHint(keys: ["A"], text: "Audio")
                            KeyHint(keys: ["S"], text: "Subtítulos")
                            KeyHint(keys: ["C"], text: "Carátula")
                            KeyHint(keys: ["←", "→"], text: "Anterior / siguiente")
                            KeyHint(keys: ["Esc", "borrar"], text: model.detailOrigin == .genres ? "Volver a la búsqueda" : "Volver al carrusel")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 18)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: movie.id)
            }
            .task(id: movie.id) { await model.loadTracks(for: movie) }
            .onAppear { KeyLog.write("[tiempo] ficha visible: \(movie.displayTitle)") }
        }
    }

    /// Elegir para esta peli entre tu carátula y la de TMDB.
    private func coverPicker(_ movie: Movie) -> some View {
        let shown = movie.shownCover ?? .mine
        return HStack(spacing: 0) {
            ForEach([CoverSource.mine, CoverSource.tmdb]) { option in
                let selected = option == shown
                Button { model.setCoverChoice(movie, option) } label: {
                    Text(option == .mine ? "Mi carátula" : "TMDB")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? .black : .white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selected ? Theme.accent : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(.white.opacity(0.08)))
        .overlay(Capsule().stroke(.white.opacity(0.15)))
        .animation(.easeInOut(duration: 0.2), value: shown)
        .help("Elige qué carátula se ve para esta peli (tecla C)")
    }

    /// Desplegables de audio y subtítulos (leídos del propio archivo).
    @ViewBuilder
    private func trackPickers(_ movie: Movie) -> some View {
        if model.tracksMovieID == movie.id, let tracks = model.tracks, !tracks.audio.isEmpty || !tracks.subtitles.isEmpty {
            HStack(spacing: 18) {
                if !tracks.audio.isEmpty {
                    trackMenu(icon: "speaker.wave.2.fill",
                              title: model.selectedAudio.flatMap { i in tracks.audio.first { $0.id == i }?.label } ?? "Automático") {
                        ForEach(tracks.audio) { t in
                            Button { model.selectedAudio = t.id } label: { checkLabel(t.label, model.selectedAudio == t.id) }
                        }
                    }
                }
                if !tracks.subtitles.isEmpty {
                    trackMenu(icon: "captions.bubble.fill",
                              title: model.selectedSubtitle.flatMap { i in tracks.subtitles.first { $0.id == i }?.label } ?? "Sin subtítulos") {
                        Button { model.selectedSubtitle = nil } label: { checkLabel("Sin subtítulos", model.selectedSubtitle == nil) }
                        Divider()
                        ForEach(tracks.subtitles) { t in
                            Button { model.selectedSubtitle = t.id } label: { checkLabel(t.label, model.selectedSubtitle == t.id) }
                        }
                    }
                }
            }
        } else if model.tracksMovieID == movie.id {
            Label("Audio y subtítulos: según tus preferencias (VLC elige la pista)", systemImage: "speaker.wave.2")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func trackMenu<Content: View>(icon: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(.white.opacity(0.08)))
        .overlay(Capsule().stroke(.white.opacity(0.15)))
    }

    @ViewBuilder
    private func checkLabel(_ text: String, _ checked: Bool) -> some View {
        if checked { Label(text, systemImage: "checkmark") } else { Text(text) }
    }

    private func backdrop(_ movie: Movie) -> some View {
        Theme.background
            .overlay {
                if let path = movie.backdropPath {
                    // Con fondo de TMDB se ve nítido; si solo hay carátula, se usa difuminada (pre-calculada).
                    let sharp = movie.info?.backdropFile != nil
                    if let img = sharp ? ImageCache.shared.image(at: path) : ImageCache.shared.blurred(at: path, radius: 40) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(sharp ? .high : .medium)
                            .scaledToFill()
                            .opacity(0.55)
                    }
                }
            }
            .overlay {
                LinearGradient(colors: [Theme.background.opacity(0.97), Theme.background.opacity(0.75), Theme.background.opacity(0.35)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay {
                LinearGradient(colors: [.clear, Theme.background.opacity(0.9)], startPoint: .center, endPoint: .bottom)
            }
            .clipped()
            .allowsHitTesting(false)
    }

    private func info(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(movie.displayTitle)
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.5), radius: 8)
                Button { model.editTitleMovie = movie } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.white.opacity(0.10)))
                        .overlay(Circle().stroke(.white.opacity(0.18)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Cambiar el título")
            }

            if movie.customTitle != nil, let tmdb = movie.info?.title {
                Text("Título puesto por ti · en TMDB: «\(tmdb)»")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            } else if let original = movie.info?.originalTitle, original != movie.displayTitle {
                Text(original)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }

            HStack(spacing: 16) {
                if let y = movie.displayYear { Text(String(y)) }
                if let r = movie.runtimeText { Label(r, systemImage: "clock") }
                if let rating = movie.info?.rating, rating > 0 {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill").foregroundStyle(Theme.accent)
                }
                if movie.isDVD { Label("DVD", systemImage: "opticaldisc") }
                if let edition = movie.edition { EditionBadge(edition: edition) }
                StatusBadge(movie: movie)
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))

            if let genres = movie.info?.genres, !genres.isEmpty {
                HStack(spacing: 8) {
                    ForEach(genres, id: \.self) { g in
                        Text(g)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(.white.opacity(0.1)))
                            .overlay(Capsule().stroke(.white.opacity(0.18)))
                    }
                }
            }

            if let tagline = movie.info?.tagline {
                Text("«\(tagline)»")
                    .font(.system(size: 17, weight: .medium, design: .serif))
                    .italic()
                    .foregroundStyle(Theme.accent.opacity(0.9))
            }

            if let overview = movie.info?.overview, !overview.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(overview)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 170)
            } else if movie.info == nil {
                VStack(alignment: .leading, spacing: 6) {
                    if let note = movie.lookupNote {
                        Label(note, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.accent)
                    }
                    Text("Para no equivocarse, no se ha descargado nada. Pulsa «Identificar» y elige tú la película correcta.")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .font(.system(size: 15))
            }

            VStack(alignment: .leading, spacing: 6) {
                if let d = movie.info?.director { credit("Dirección", d) }
                if let cast = movie.info?.cast, !cast.isEmpty { credit("Reparto", cast.joined(separator: ", ")) }
            }

            trackPickers(movie)
                .padding(.top, 4)

            HStack(spacing: 12) {
                // «Seguir viendo»: si la dejaste a medias en el reproductor integrado.
                let resume = model.useEmbeddedPlayer && !movie.isDVD ? movie.resumeSeconds : nil
                Button { model.play(movie) } label: {
                    Label(resume.map { "Continuar · " + resumeText($0) } ?? "Reproducir", systemImage: "play.fill")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 30).padding(.vertical, 12)
                        .background(Capsule().fill(Theme.accent))
                        .shadow(color: Theme.accent.opacity(0.55), radius: 16)
                }
                .buttonStyle(.plain)
                if resume != nil {
                    GlassButton(icon: "backward.end.fill", label: "Desde el principio") { model.play(movie, fromStart: true) }
                }

                GlassButton(icon: "wand.and.stars", label: movie.info == nil ? "Identificar" : "Corregir datos") { model.fixMovie = movie }
                GlassButton(icon: "folder", label: "Mostrar en Finder") { reveal(movie) }
            }
            .padding(.top, 8)

            Text(movie.relativePath)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.35))
                .lineLimit(1).truncationMode(.middle)
        }
    }

    /// 3725 s → «desde 1 h 02 min»
    private func resumeText(_ seconds: Double) -> String {
        let minutes = Int(seconds) / 60
        return minutes >= 60 ? "desde \(minutes / 60) h \(String(format: "%02d", minutes % 60)) min" : "desde \(minutes) min"
    }

    private func credit(_ label: String, _ value: String) -> some View {
        (Text(label + ": ").foregroundStyle(.white.opacity(0.5)) + Text(value).foregroundStyle(.white.opacity(0.9)))
            .font(.system(size: 14))
            .lineLimit(2)
    }

    private func reveal(_ movie: Movie) {
        guard let root = model.db?.rootPath else { return }
        let url = URL(fileURLWithPath: root).appendingPathComponent(movie.relativePath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            model.alert = AppAlert(title: "No encuentro el archivo", message: "Comprueba que el NAS está conectado.", offersConnect: model.db?.remountURL != nil)
        }
    }
}
