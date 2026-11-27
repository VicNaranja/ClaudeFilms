import SwiftUI

@main
enum Launcher {
    static func main() {
        let args = CommandLine.arguments
        if args.count >= 3, args[1] == "--scan-test" {
            ScanTest.run(path: args[2])
            return
        }
        if args.count >= 3, args[1] == "--import" {
            ScanTest.importLibrary(path: args[2])
            return
        }
        // ClaudeFilms --find "texto" : prueba el buscador de la pantalla principal (en tu biblioteca)
        if args.count >= 3, args[1] == "--find" {
            MainActor.assumeIsolated {
                let model = AppModel()
                let r = model.searchResults(args[2])
                print("«\(args[2])» → \(r.count) resultados")
                for m in r { print("   \(m.displayTitle) (\(m.displayYear.map(String.init) ?? "?"))") }
            }
            return
        }
        // ClaudeFilms --samples : carátulas que saldrían en los géneros (simula dos arranques)
        if args.count >= 2, args[1] == "--samples" {
            MainActor.assumeIsolated {
                let original = UserDefaults.standard.string(forKey: "genreSource")
                for source in [GenreSource.folders, .tmdb] {
                    for n in 1...2 {
                        let model = AppModel()
                        model.genreSource = source
                        let entries = model.genreEntries
                        let ids = entries.flatMap { $0.samples.map(\.id) }
                        print("— \(source.label), arranque \(n): \(entries.count) tarjetas, \(ids.count) carátulas, repetidas: \(ids.count - Set(ids).count)")
                        for e in entries.prefix(2) {
                            print("   \(e.name): " + e.samples.map(\.displayTitle).joined(separator: " · "))
                        }
                    }
                }
                UserDefaults.standard.set(original, forKey: "genreSource")   // deja el ajuste como estaba
            }
            return
        }
        // ClaudeFilms --bench : mide lo que cuesta calcular listas y búsquedas (10 veces cada una)
        if args.count >= 2, args[1] == "--bench" {
            MainActor.assumeIsolated {
                let model = AppModel()
                func time(_ name: String, _ block: () -> Void) {
                    let start = Date()
                    for _ in 0..<10 { block() }
                    print(String(format: "%-28@ %7.1f ms por vez", name as NSString, Date().timeIntervalSince(start) * 100))
                }
                time("Lista «Todas»") { _ = model.movies(for: .all) }
                time("Búsqueda «a» (muchas)") { _ = model.searchResults("a") }
                time("Búsqueda «bruce willis»") { _ = model.searchResults("bruce willis") }
                time("Tarjetas de género") { _ = model.genreEntries }
                model.filter = .search("a"); model.carouselIndex = 50
                time("Peli actual (desde búsqueda)") { _ = model.currentMovie }
            }
            return
        }
        // ClaudeFilms --search "título" [año] : busca en TMDB y lista los resultados
        if args.count >= 3, args[1] == "--search" {
            guard let key = KeyStore.load() else { print("No hay clave de TMDB"); return }
            let query = args[2], year = args.count > 3 ? Int(args[3]) : nil
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                do {
                    let results = try await TMDBClient(credential: key).search(query, year: year)
                    for r in results.prefix(12) {
                        let orig = (r.original_title.map { $0 != r.title ? " · original: \($0)" : "" }) ?? ""
                        print("\(r.year.map(String.init) ?? "????")  \(r.title)\(orig)  [\(r.vote_count ?? 0) votos]")
                    }
                    if results.isEmpty { print("Sin resultados") }
                } catch { print("Error: \(error.localizedDescription)") }
                done.signal()
            }
            done.wait()
            return
        }
        // ClaudeFilms --tracks archivo.mkv : muestra las pistas y lo que se preseleccionaría
        if args.count >= 3, args[1] == "--tracks" {
            guard let t = MKVReader.tracks(at: URL(fileURLWithPath: args[2])) else { print("Sin pistas legibles"); return }
            let a = PlaybackSettings.defaultAudio(t), s = PlaybackSettings.defaultSubtitle(t)
            for x in t.audio { print("\(x.id == a ? "▶︎" : " ") audio \(x.id): \(x.label)") }
            for x in t.subtitles { print("\(x.id == s ? "▶︎" : " ") subs  \(x.id): \(x.label)") }
            if s == nil { print("▶︎ sin subtítulos") }
            return
        }
        // ClaudeFilms --lookup-test : prueba la búsqueda estricta sin descargar ni guardar nada
        if args.count >= 2, args[1] == "--lookup-test" {
            ScanTest.lookupTest(tsvOut: args.count >= 3 ? args[2] : nil)
            return
        }
        // ClaudeFilms --render carousel|detail|genres ANCHO ALTO salida.png [índice]
        if args.count >= 6, args[1] == "--render" {
            MainActor.assumeIsolated {
                RenderTest.run(screen: args[2], width: Double(args[3]) ?? 1600, height: Double(args[4]) ?? 900,
                               out: args[5], pick: args.count > 6 ? args[6] : "0")
            }
            return
        }
        // Sin la «Pantalla completa» de macOS en el menú (usamos la propia, ⌃⌘F) ni pestañas de ventana.
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")
        NSWindow.allowsAutomaticWindowTabbing = false
        ClaudeFilmsApp.main()
    }
}

struct ClaudeFilmsApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("ClaudeFilms") {
            RootView()
                .environmentObject(model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { model.showSettings = true }
                    .keyboardShortcut(",")
            }
            CommandGroup(after: .toolbar) {
                Button(model.isFullScreen ? "Salir de pantalla completa" : "Pantalla completa") {
                    model.toggleFullScreen()
                }
                .keyboardShortcut("f", modifiers: [.control, .command])
            }
            CommandGroup(after: .textEditing) {
                Button("Buscar película") { model.focusSearch() }
                    .keyboardShortcut("f")
                    .disabled(model.db == nil)
            }
            CommandMenu("Biblioteca") {
                Button("Actualizar biblioteca") { model.refreshLibrary() }
                    .keyboardShortcut("r")
                    .disabled(model.busy || model.db == nil)
                Button("Mostrar base de datos en el Finder") { model.revealDatabase() }
            }
        }
    }
}

/// Dibuja una pantalla a un tamaño concreto en un PNG (para revisar el diseño sin abrir ventanas).
@MainActor
enum RenderTest {
    /// `pick`: índice en «Todas» o parte del nombre del archivo (p. ej. "Scratch").
    static func run(screen: String, width: Double, height: Double, out: String, pick: String) {
        _ = NSApplication.shared
        let model = AppModel()
        model.filter = .all
        if let i = Int(pick) {
            model.carouselIndex = i
        } else if let i = model.carouselMovies.firstIndex(where: { $0.relativePath.localizedCaseInsensitiveContains(pick) }) {
            model.carouselIndex = i
        }
        let content: AnyView
        switch screen {
        case "detail": model.screen = .detail; content = AnyView(DetailView())
        case "genres": model.screen = .genres; content = AnyView(GenresView())
        default: model.screen = .carousel; content = AnyView(CarouselView())
        }
        let view = ZStack { Theme.background; content }
            .environmentObject(model)
            .environment(\.colorScheme, .dark)
            .frame(width: width, height: height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let img = renderer.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("No se pudo dibujar"); return
        }
        try? png.write(to: URL(fileURLWithPath: out))
        print("Guardado \(out)")
    }
}

/// Modo de prueba por terminal: `ClaudeFilms --scan-test /Volumes/Pelis`
enum ScanTest {
    static func run(path: String) {
        do {
            let movies = try LibraryScanner.scan(root: URL(fileURLWithPath: path))
            for m in movies {
                let q = TitleParser.queries(relativePath: m.relativePath, isDVD: m.isDVD)
                    .map { "\($0.title)\($0.year.map { " (\($0))" } ?? "")" }
                    .joined(separator: "  |  ")
                let ed = m.edition.map { "   «\($0)»" } ?? ""
                print("\(m.localCoverFile == nil ? "  " : "🖼 ")\(m.isDVD ? "[DVD] " : "")\(m.relativePath)\n      → \(q)\(ed)")
            }
            print("\nTotal: \(movies.count) películas · con carátula local: \(movies.filter { $0.localCoverFile != nil }.count)")
        } catch {
            print("Error: \(error)")
        }
    }

    /// Pasa la búsqueda estricta por toda la biblioteca y muestra qué saldría (no descarga ni guarda nada).
    /// Simula «Identificar con TMDB (solo seguras)»: mismas pelis (las que no tienen datos) y
    /// mismas reglas, pero sin guardar ni descargar nada. `tsvOut`: guarda también los resultados en TSV.
    static func lookupTest(tsvOut: String? = nil) {
        guard let key = KeyStore.load() else { print("No hay clave de TMDB guardada"); return }
        guard let data = try? Data(contentsOf: AppPaths.database),
              let db = try? PropertyListDecoder().decode(LibraryDatabase.self, from: data) else {
            print("No hay base de datos"); return
        }
        let client = TMDBClient(credential: key)
        let excluded = AppModel.multiMovieFolders(db.movies)
        let movies = db.movies.filter { $0.info == nil }
        print("Pelis con datos (no se tocan): \(db.movies.count - movies.count) · a simular: \(movies.count)")
        let done = DispatchSemaphore(value: 0)

        Task.detached {
            var lines: [(path: String, kind: Int, text: String)] = []
            await withTaskGroup(of: (String, Int, String).self) { group in
                var it = movies.makeIterator()
                func add() {
                    guard let m = it.next() else { return }
                    group.addTask {
                        do {
                            switch try await client.lookup(m, excludedFolders: excluded) {
                            case .sure(let r): return (m.relativePath, 0, "✓ \(r.title) (\(r.year.map(String.init) ?? "?"))")
                            case .doubtful(let note): return (m.relativePath, 1, "? \(note)")
                            case .notFound: return (m.relativePath, 2, "✗ no encontrada")
                            }
                        } catch {
                            return (m.relativePath, 3, "ERROR \(error.localizedDescription)")
                        }
                    }
                }
                for _ in 0..<4 { add() }
                while let r = await group.next() {
                    lines.append((r.0, r.1, r.2))
                    add()
                }
            }
            for l in lines.sorted(by: { ($0.kind, $0.path) < ($1.kind, $1.path) }) {
                print("\(l.text)\n      ← \(l.path)")
            }
            let c = { (k: Int) in lines.filter { $0.kind == k }.count }
            print("\nRESUMEN: \(c(0)) seguras · \(c(1)) con dudas · \(c(2)) no encontradas · \(c(3)) errores · total \(lines.count)")
            if let tsvOut {
                let tsv = lines.map { "\($0.kind)\t\($0.path)\t\($0.text)" }.joined(separator: "\n")
                try? tsv.write(toFile: tsvOut, atomically: true, encoding: .utf8)
            }
            done.signal()
        }
        done.wait()
    }

    /// Escanea la carpeta y guarda la base de datos (sin TMDB). `ClaudeFilms --import /Volumes/Pelis`
    static func importLibrary(path: String) {
        do {
            let root = URL(fileURLWithPath: path).standardizedFileURL
            let movies = try LibraryScanner.scan(root: root)
            let remount = (try? root.resourceValues(forKeys: [.volumeURLForRemountingKey]))?.volumeURLForRemounting?.absoluteString
            var db = LibraryDatabase(rootPath: root.path, remountURL: remount, lastScan: Date(), movies: movies)
            // Conserva la información ya descargada si existía una base de datos previa.
            if let data = try? Data(contentsOf: AppPaths.database),
               let old = try? PropertyListDecoder().decode(LibraryDatabase.self, from: data), old.rootPath == root.path {
                db.movies = AppModel.merge(scanned: movies, into: old.movies)
            }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            try encoder.encode(db).write(to: AppPaths.database, options: .atomic)
            print("Guardadas \(movies.count) películas en \(AppPaths.database.path)")
        } catch {
            print("Error: \(error)")
        }
    }
}
