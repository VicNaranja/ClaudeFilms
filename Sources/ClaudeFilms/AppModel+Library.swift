import SwiftUI
import AppKit

extension AppModel {
    // MARK: - Carpeta

    func pickFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Elige la carpeta de tus películas"
        panel.prompt = "Elegir"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let root = db?.rootPath { panel.directoryURL = URL(fileURLWithPath: root) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    func setRoot(_ url: URL) {
        let path = url.standardizedFileURL.path
        // Dirección de red del volumen (smb://…) para poder reconectar el NAS si se desconecta.
        let remountString = (try? url.resourceValues(forKeys: [.volumeURLForRemountingKey]))?.volumeURLForRemounting?.absoluteString
        if db?.rootPath == path {
            db?.remountURL = remountString ?? db?.remountURL
        } else {
            db = LibraryDatabase(rootPath: path, remountURL: remountString, lastScan: nil, movies: [])
            genreIndex = 0
            carouselIndex = 0
        }
        save()
    }

    // MARK: - Actualizar (solo carpetas)

    /// «Actualizar»: vuelve a recorrer las carpetas, añade las pelis nuevas y quita las borradas.
    /// No consulta TMDB: eso se hace a mano (ficha / Revisar pendientes) o con identifyWithTMDB().
    func refreshLibrary() {
        guard !busy, let db else { return }
        busy = true
        progress = nil
        statusText = "Buscando películas en la carpeta…"
        let root = URL(fileURLWithPath: db.rootPath)

        Task {
            defer {
                busy = false
                progress = nil
            }
            do {
                let scanned = try await Task.detached(priority: .userInitiated) {
                    try LibraryScanner.scan(root: root)
                }.value
                let before = Set(self.allMovies.map(\.relativePath))
                let merged = Self.merge(scanned: scanned, into: self.allMovies)
                let after = Set(merged.map(\.relativePath))
                let added = after.subtracting(before).count
                let removed = before.subtracting(after).count
                self.db?.movies = merged
                self.db?.lastScan = Date()
                if self.db?.remountURL == nil { self.setRoot(root) }
                self.save()
                if added == 0 && removed == 0 {
                    statusText = "Biblioteca al día · \(merged.count) películas, sin cambios"
                } else {
                    var parts: [String] = []
                    if added > 0 { parts.append("\(added) \(added == 1 ? "nueva" : "nuevas")") }
                    if removed > 0 { parts.append("\(removed) \(removed == 1 ? "quitada" : "quitadas")") }
                    statusText = "Biblioteca actualizada: " + parts.joined(separator: " · ")
                }
                clearStatusSoon(after: 6)
            } catch {
                statusText = nil
                alert = AppAlert(
                    title: "No puedo leer la carpeta",
                    message: "No se puede acceder a \(root.path). Comprueba que el NAS está encendido y conectado.",
                    offersConnect: self.db?.remountURL != nil
                )
            }
        }
    }

    // MARK: - Identificación automática con TMDB (solo cuando se pide, desde Ajustes)

    /// Busca en TMDB las pelis sin datos y asigna solo las seguras. `redownloadAll` rehace también
    /// las ya identificadas automáticamente (nunca las elegidas a mano).
    func identifyWithTMDB(redownloadAll: Bool = false) {
        guard !busy, db != nil else { return }
        busy = true
        Task {
            defer {
                busy = false
                progress = nil
            }
            await fetchInfo(redownloadAll: redownloadAll)
        }
    }

    /// Une lo escaneado con lo que ya había. Si una peli se ha movido o renombrado de carpeta,
    /// se reconoce por el nombre del archivo y conserva sus datos (y las correcciones manuales).
    nonisolated static func merge(scanned: [Movie], into old: [Movie]) -> [Movie] {
        let byPath = Dictionary(old.map { ($0.relativePath, $0) }, uniquingKeysWith: { a, _ in a })
        let scannedPaths = Set(scanned.map(\.relativePath))
        // Pelis que ya no están en su sitio, indexadas por nombre de archivo (solo si el nombre es único).
        let orphans = old.filter { !scannedPaths.contains($0.relativePath) }
        var byFileName: [String: Movie] = [:]
        for (name, list) in Dictionary(grouping: orphans, by: \.fileName) where list.count == 1 {
            byFileName[name] = list[0]
        }

        return scanned.map { new in
            var m = new
            if let prev = byPath[m.relativePath] ?? byFileName[m.fileName] {
                m.info = prev.info
                m.manualMatch = prev.manualMatch
                m.lookupFailed = prev.lookupFailed
                m.lookupNote = prev.lookupNote
                m.customTitle = prev.customTitle
                m.coverChoice = prev.coverChoice
                m.resumeSeconds = prev.resumeSeconds
                m.addedDate = prev.addedDate
            }
            return m
        }
    }

    /// Carpetas que contienen más de una película (sagas): su nombre no identifica una peli concreta.
    nonisolated static func multiMovieFolders(_ movies: [Movie]) -> Set<String> {
        var counts: [String: Int] = [:]
        for m in movies {
            let comps = m.relativePath.split(separator: "/").map(String.init).dropLast()
            for i in comps.indices { counts[comps[...i].joined(separator: "/"), default: 0] += 1 }
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    private func fetchInfo(redownloadAll: Bool) async {
        // Solo las que no tienen datos (o todas las automáticas si se pide rehacer).
        // Las elegidas a mano no se tocan nunca.
        let pending = allMovies.filter { redownloadAll ? !$0.manualMatch : $0.info == nil }
        guard !pending.isEmpty else {
            statusText = "Todas las películas tienen ya sus datos"
            clearStatusSoon(after: 6)
            return
        }
        guard let key = KeyStore.load(), !key.isEmpty else {
            statusText = "Añade tu clave de TMDB en Ajustes para descargar carátulas e información."
            return
        }

        let client = TMDBClient(credential: key)
        let excluded = Self.multiMovieFolders(allMovies)
        let total = pending.count
        var done = 0
        var found = 0
        var doubtful = 0
        progress = 0
        statusText = "Buscando en TMDB… 0 de \(total)"

        // Resultado de cada peli: datos descargados, o el motivo por el que se queda sin identificar.
        enum Outcome { case info(MovieInfo), doubt(String), notFound }

        await withTaskGroup(of: (String, Result<Outcome, Error>).self) { group in
            var queue = pending.makeIterator()
            func addNext() {
                guard let m = queue.next() else { return }
                group.addTask {
                    do {
                        switch try await client.lookup(m, excludedFolders: excluded) {
                        case .sure(let r): return (m.relativePath, .success(.info(try await client.info(for: r.id))))
                        case .doubtful(let note): return (m.relativePath, .success(.doubt(note)))
                        case .notFound: return (m.relativePath, .success(.notFound))
                        }
                    } catch {
                        return (m.relativePath, .failure(error))
                    }
                }
            }
            for _ in 0..<4 { addNext() }

            loop: while let (path, result) = await group.next() {
                done += 1
                switch result {
                case .success(let outcome):
                    if let i = db?.movies.firstIndex(where: { $0.relativePath == path }) {
                        switch outcome {
                        case .info(let info):
                            db?.movies[i].info = info
                            db?.movies[i].lookupFailed = false
                            db?.movies[i].lookupNote = nil
                            found += 1
                        case .doubt(let note):
                            // Con dudas no se descarga nada: la peli queda para revisarla a mano.
                            db?.movies[i].info = nil
                            db?.movies[i].lookupFailed = false
                            db?.movies[i].lookupNote = note
                            doubtful += 1
                        case .notFound:
                            db?.movies[i].info = nil
                            db?.movies[i].lookupFailed = true
                            db?.movies[i].lookupNote = "No se ha encontrado en TMDB con el nombre del archivo ni de la carpeta."
                        }
                    }
                case .failure(let error):
                    if case TMDBError.invalidKey = error {
                        group.cancelAll()
                        alert = AppAlert(title: "Clave de TMDB no válida", message: "Revisa la clave en Ajustes.")
                        break loop
                    }
                }
                progress = Double(done) / Double(total)
                statusText = "Buscando en TMDB… \(done) de \(total)"
                if done % 15 == 0 { save() }
                addNext()
            }
        }
        save()
        let missing = allMovies.filter { $0.info == nil }.count
        statusText = missing == 0
            ? "¡Listo! \(found) películas identificadas con seguridad."
            : "Listo: \(found) identificadas con seguridad · \(missing) pendientes de revisar (\(doubtful) con dudas)."
        clearStatusSoon(after: 10)
    }

    // MARK: - Revisión una a una

    func startReview() {
        reviewQueue = movies(for: .unidentified).map(\.relativePath)
        reviewTotal = reviewQueue.count
        showCurrentReview()
    }

    func advanceReview() {
        if !reviewQueue.isEmpty { reviewQueue.removeFirst() }
        fixMovie = nil
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)   // deja cerrar la hoja antes de abrir la siguiente
            showCurrentReview()
        }
    }

    func endReview() {
        reviewQueue = []
        fixMovie = nil
    }

    private func showCurrentReview() {
        while let first = reviewQueue.first {
            if let m = allMovies.first(where: { $0.relativePath == first }), m.info == nil {
                fixMovie = m
                return
            }
            reviewQueue.removeFirst()
        }
        fixMovie = nil
    }

    private func clearStatusSoon(after seconds: Double = 4) {
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !busy { statusText = nil }
        }
    }

    // MARK: - Corrección manual

    func searchTMDB(_ query: String, year: Int?) async throws -> [TMDBSearchResult] {
        guard let key = KeyStore.load() else { throw TMDBError.invalidKey }
        return try await TMDBClient(credential: key).search(query, year: year)
    }

    func applyMatch(_ movie: Movie, tmdbID: Int) async throws {
        guard let key = KeyStore.load() else { throw TMDBError.invalidKey }
        let info = try await TMDBClient(credential: key).info(for: tmdbID)
        guard let i = db?.movies.firstIndex(where: { $0.relativePath == movie.relativePath }) else { return }
        let currentID = currentMovie?.id
        db?.movies[i].info = info
        db?.movies[i].manualMatch = true
        db?.movies[i].lookupFailed = false
        db?.movies[i].lookupNote = nil
        save()
        // Mantener la selección en la misma película aunque cambie el orden.
        if let currentID, let idx = carouselMovies.firstIndex(where: { $0.id == currentID }) {
            carouselIndex = idx
        } else {
            carouselIndex = min(carouselIndex, max(carouselMovies.count - 1, 0))
            if carouselMovies.isEmpty { screen = .genres }
        }
    }

    // MARK: - Título propio

    /// Pone (o quita, con nil) el título propio de una peli, manteniendo la selección en ella.
    func setCustomTitle(_ movie: Movie, _ title: String?) {
        guard let i = db?.movies.firstIndex(where: { $0.relativePath == movie.relativePath }) else { return }
        let currentID = currentMovie?.id
        var value = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if value?.isEmpty == true || value == db?.movies[i].defaultTitle { value = nil }
        db?.movies[i].customTitle = value
        save()
        if let currentID, let idx = carouselMovies.firstIndex(where: { $0.id == currentID }) {
            carouselIndex = idx
        }
    }

    // MARK: - Carátula por película

    /// Elige qué carátula se muestra para esta peli (la tuya o la de TMDB).
    func setCoverChoice(_ movie: Movie, _ choice: CoverSource) {
        guard let i = db?.movies.firstIndex(where: { $0.relativePath == movie.relativePath }) else { return }
        db?.movies[i].coverChoice = choice.rawValue
        save()
    }

    func toggleCover(_ movie: Movie) {
        guard movie.hasBothCovers else { return }
        setCoverChoice(movie, movie.shownCover == .tmdb ? .mine : .tmdb)
    }

    // MARK: - Clave

    func saveKey(_ key: String) async -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            try await TMDBClient(credential: trimmed).validate()
            KeyStore.save(trimmed)
            hasKey = true
            return true
        } catch {
            return false
        }
    }

    func revealDatabase() {
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.database])
    }
}
