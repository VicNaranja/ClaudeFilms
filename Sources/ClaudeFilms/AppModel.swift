import SwiftUI
import AppKit

@MainActor
final class AppModel: ObservableObject {
    // Biblioteca
    @Published var db: LibraryDatabase? {
        didSet {
            CoverSettings.updateShared(db?.movies ?? [])
            invalidateCaches()
        }
    }

    // MARK: - Cachés (listas, búsquedas y géneros ya calculados)
    //
    // Las pantallas piden estas listas muchas veces al dibujarse; recalcularlas cada vez (ordenar
    // 350 pelis, buscar sin tildes en título, reparto…) hacía la app lenta. Se calculan una vez y
    // se tiran cuando cambia la biblioteca, los títulos o los géneros.
    private var listCache: [GenreFilter: [Movie]] = [:]
    private var searchCache: [String: [Movie]] = [:]
    private var searchIndex: [String: String] = [:]          // id de la peli → texto para buscar
    private var genreEntriesCache: [GenreEntry]?

    func invalidateCaches() {
        listCache.removeAll()
        searchCache.removeAll()
        searchIndex.removeAll()
        genreEntriesCache = nil
    }
    @Published var busy = false
    @Published var statusText: String?
    @Published var progress: Double?
    @Published var hasKey = KeyStore.exists()

    // Navegación
    @Published var screen: Screen = .welcome {
        didSet {
            if oldValue != screen {
                KeyLog.write("pantalla \(oldValue) -> \(screen) \(Self.windowState())")
                lastScreenChange = Date()
                Self.wakeRunLoop()
                scheduleStaleCheck()
            }
        }
    }

    // MARK: - Pantallas que no se pintan («hay que darle dos veces»)

    /// Última pantalla que SwiftUI ha llegado a mostrar (la marca RootView al aparecer cada una).
    private var shownScreen: Screen = .welcome
    private var staleCheck: DispatchWorkItem?
    private var remedyApplied: Int?

    /// RootView avisa aquí cuando una pantalla aparece de verdad.
    func screenAppeared(_ s: Screen) {
        shownScreen = s
        if let r = remedyApplied, s == screen {
            KeyLog.write("[atasco] resuelto tras el remedio \(r)")
            remedyApplied = nil
        }
        KeyLog.write("[vista] \(s) visible")
    }

    /// Tras cambiar de pantalla, comprueba que de verdad se ha pintado. A veces macOS deja el
    /// cambio en espera hasta el siguiente evento (una tecla, mover el ratón): la app ya está en
    /// la pantalla nueva pero se sigue viendo la anterior. Si pasa, se le da un empujón.
    private func scheduleStaleCheck(step: Int = 1) {
        if step == 1 { remedyApplied = nil }
        staleCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.shownScreen != self.screen else { return }
                KeyLog.write("[atasco] \(self.screen) sin pintar a los \(step * 80) ms: remedio \(step)")
                self.remedyApplied = step
                Self.nudgeRedraw(step)
                if step < 3 { self.scheduleStaleCheck(step: step + 1) }
            }
        }
        staleCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    /// Empujones para que SwiftUI aplique los cambios pendientes.
    ///
    /// Lo que desatasca la pantalla es que llegue un evento de teclado o ratón. Comprobado con la
    /// app atascada: un «soltar mayúsculas» (sin que estuviera pulsada) la desatasca al instante.
    /// Es un evento que no hace nada: no escribe, no mueve el ratón ni activa ningún atajo.
    /// (Descartados: actualizar ventanas o maquetar a mano, y un movimiento de ratón interno.)
    @MainActor static func nudgeRedraw(_ step: Int) {
        guard let w = WindowManager.shared.window ?? NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        switch step {
        case 1:
            // Dentro de la propia app.
            if let e = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: [],
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: "",
                                        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 0x38) {
                NSApp.postEvent(e, atStart: false)
            }
        case 2:
            // El mismo evento, pero enviado a través del sistema (como llega una tecla de verdad).
            if let e = CGEvent(keyboardEventSource: nil, virtualKey: 0x38, keyDown: false) {
                e.type = .flagsChanged
                e.flags = []
                e.postToPid(ProcessInfo.processInfo.processIdentifier)
            }
        default:
            // Preguntar por el contenido de la ventana y pintarla entera a la fuerza.
            _ = w.contentView?.accessibilityChildren()
            w.contentView?.display()
        }
    }

    /// Fuerza que la pantalla se redibuje ya. Sin esto, a veces el cambio (p. ej. entrar en un
    /// género) no se veía hasta el siguiente evento: «hay que darle dos veces».
    static func wakeRunLoop() {
        DispatchQueue.main.async {
            if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                          context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(e, atStart: false)
            }
        }
    }

    private var lastScreenChange = Date.distantPast

    /// Estado de la ventana para el registro de diagnóstico.
    static func windowState() -> String {
        guard let w = WindowManager.shared.window else { return "[sin ventana]" }
        return "[ventana \(Int(w.frame.width))x\(Int(w.frame.height)) completa=\(WindowManager.shared.isFullScreen) visible=\(w.occlusionState.contains(.visible)) activa=\(NSApp.isActive) clave=\(w.isKeyWindow)]"
    }
    @Published var genreIndex = 0
    @Published var filter: GenreFilter = .all
    @Published var genreSource: GenreSource = GenreSource(rawValue: UserDefaults.standard.string(forKey: "genreSource") ?? "") ?? .tmdb {
        didSet {
            UserDefaults.standard.set(genreSource.rawValue, forKey: "genreSource")
            genreEntriesCache = nil
            genreIndex = 0
            filter = .all
        }
    }
    @Published var carouselIndex = 0
    var genreColumns = 4
    @Published var searchText = "" {
        didSet { if searchText != oldValue { searchSelection = 0 } }   // nueva búsqueda: la 1ª seleccionada
    }
    /// Peli seleccionada en los resultados de búsqueda (para moverse con el teclado).
    @Published var searchSelection = 0
    /// Columnas del muro de resultados (para que ↑ ↓ salten una fila).
    var searchColumns = 5

    private var currentSearchResults: [Movie] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? [] : searchResults(q)
    }

    private func moveSearchSelection(_ delta: Int, vertical: Bool) {
        let count = currentSearchResults.count
        guard count > 0 else { return }
        let step = vertical ? delta * max(searchColumns, 1) : delta
        searchSelection = min(max(searchSelection + step, 0), count - 1)
    }

    /// Enter en la búsqueda: abre la ficha de la peli seleccionada.
    func openSelectedSearchResult() {
        let results = currentSearchResults
        guard !results.isEmpty else { return }
        openSearchResult(results[min(searchSelection, results.count - 1)])
    }
    @Published var searchFocusRequest = 0
    /// Pantalla a la que vuelve la ficha: el carrusel, o la búsqueda si se entró desde sus resultados.
    @Published var detailOrigin: Screen = .carousel
    /// Se incrementa al volver de VLC para reconstruir la pantalla y evitar imágenes congeladas.
    @Published var uiRefresh = 0
    /// Pantalla completa propia (sin cambiar de escritorio).
    @Published var isFullScreen = false

    func attachWindow(_ w: NSWindow) {
        WindowManager.shared.onChange = { [weak self] value in self?.isFullScreen = value }
        WindowManager.shared.attach(w)
    }

    func toggleFullScreen() { WindowManager.shared.toggle() }

    // Audio y subtítulos de la peli abierta en la ficha
    @Published var tracks: MovieTracks?
    @Published var selectedAudio: Int?
    @Published var selectedSubtitle: Int?          // nil = sin subtítulos
    var tracksMovieID: String?
    @Published var audioPref: AudioPref = PlaybackSettings.audio {
        didSet { PlaybackSettings.audio = audioPref; UserDefaults.standard.set(audioPref.rawValue, forKey: "audioPref") }
    }
    @Published var useEmbeddedPlayer: Bool = PlaybackSettings.useEmbedded {
        didSet { PlaybackSettings.useEmbedded = useEmbeddedPlayer; UserDefaults.standard.set(useEmbeddedPlayer, forKey: "embeddedPlayer") }
    }
    /// Reproductor integrado (se crea la primera vez que se usa).
    lazy var embedded = EmbeddedPlayer()
    var enteredFullScreenForPlayback = false
    var playingMovieID: String?
    @Published var subtitlePref: SubtitlePref = PlaybackSettings.subtitles {
        didSet { PlaybackSettings.subtitles = subtitlePref; UserDefaults.standard.set(subtitlePref.rawValue, forKey: "subtitlePref") }
    }

    // Títulos
    @Published var titleSource: TitleSource = TitleSettings.source {
        didSet {
            TitleSettings.source = titleSource
            UserDefaults.standard.set(titleSource.rawValue, forKey: "titleSource")
            invalidateCaches()                 // cambia el orden y lo que se busca
        }
    }

    // Carátulas
    @Published var coverSource: CoverSource = CoverSettings.source {
        didSet {
            CoverSettings.source = coverSource
            UserDefaults.standard.set(coverSource.rawValue, forKey: "coverSource")
        }
    }
    @Published var tmdbCoversForSagas: Bool = CoverSettings.tmdbForSagas {
        didSet {
            CoverSettings.tmdbForSagas = tmdbCoversForSagas
            UserDefaults.standard.set(tmdbCoversForSagas, forKey: "tmdbCoversForSagas")
        }
    }

    // Ventanas
    @Published var showSettings = false
    @Published var fixMovie: Movie?
    @Published var editTitleMovie: Movie?
    @Published var alert: AppAlert?
    @Published var reviewQueue: [String] = []     // pelis pendientes en el modo «Revisar pendientes»
    var reviewTotal = 0
    var isReviewing: Bool { !reviewQueue.isEmpty }

    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var mouseMonitor: Any?
    private var activationObserver: Any?
    private var quitObserver: Any?
    private var samplesTimer: Timer?
    /// Semilla del sorteo de carátulas de los géneros (nueva en cada arranque y cada 5 min).
    @Published private(set) var samplesSeed = UInt64.random(in: 0...UInt64.max)
    private var playbackPending = false
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollStep = Date.distantPast

    init() {
        load()
        CoverSettings.updateShared(db?.movies ?? [])
        screen = db == nil ? .welcome : .genres
        installKeyMonitor()
        MainThreadWatchdog.start()
        watchAppActivation()
        startSamplesRotation()
        // Al cerrar la app con una peli en marcha, se guarda por dónde iba.
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveResumeOnQuit() }
        }
    }

    // MARK: - Persistencia (XML)

    func load() {
        guard let data = try? Data(contentsOf: AppPaths.database) else { return }
        db = try? PropertyListDecoder().decode(LibraryDatabase.self, from: data)
    }

    func save() {
        guard let db else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        if let data = try? encoder.encode(db) {
            try? data.write(to: AppPaths.database, options: .atomic)
        }
    }

    // MARK: - Consultas

    var allMovies: [Movie] { db?.movies ?? [] }

    func movies(for filter: GenreFilter) -> [Movie] {
        if let cached = listCache[filter] { return cached }
        let list: [Movie]
        switch filter {
        case .all: list = allMovies
        case .unidentified: list = allMovies.filter { $0.info == nil }
        case .genre(let g): list = allMovies.filter { $0.info?.genres.contains(g) == true }
        case .folder(let f): list = allMovies.filter { folderName($0) == f }
        case .search(let q): list = searchResults(q)          // ya viene ordenada
        }
        let sorted: [Movie]
        if case .search = filter { sorted = list } else {
            sorted = list.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        }
        listCache[filter] = sorted
        return sorted
    }

    var carouselMovies: [Movie] { movies(for: filter) }

    var currentMovie: Movie? {
        let list = carouselMovies
        guard !list.isEmpty else { return nil }
        return list[min(max(carouselIndex, 0), list.count - 1)]
    }

    /// Nombre bonito de la carpeta de género de una película ("Otras" si está suelta en la raíz).
    func folderName(_ m: Movie) -> String {
        let f = TitleParser.folderGenre(relativePath: m.relativePath)
        return f.isEmpty ? "Otras" : f
    }

    var genreEntries: [GenreEntry] {
        if let cached = genreEntriesCache { return cached }
        let entries = computeGenreEntries()
        genreEntriesCache = entries
        return entries
    }

    private func computeGenreEntries() -> [GenreEntry] {
        let movies = allMovies
        // Pelis ya usadas en alguna tarjeta: no se repiten (primero «Todas», luego cada género).
        var used = Set<String>()
        func samples(_ list: [Movie]) -> [Movie] {
            let picked = self.samples(list, excluding: used)
            used.formUnion(picked.map(\.id))
            return picked
        }
        var entries = [GenreEntry(filter: .all, name: "Todas", count: movies.count, samples: samples(movies))]

        switch genreSource {
        case .folders:
            let byFolder = Dictionary(grouping: movies, by: folderName)
            for (f, list) in byFolder.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
                entries.append(GenreEntry(filter: .folder(f), name: f, count: list.count, samples: samples(list)))
            }
        case .tmdb:
            var byGenre: [String: [Movie]] = [:]
            for m in movies {
                for g in m.info?.genres ?? [] { byGenre[g, default: []].append(m) }
            }
            for (g, list) in byGenre.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
                entries.append(GenreEntry(filter: .genre(g), name: g, count: list.count, samples: samples(list)))
            }
            let unidentified = movies.filter { $0.info == nil }
            if !unidentified.isEmpty {
                entries.append(GenreEntry(filter: .unidentified, name: "Sin identificar", count: unidentified.count, samples: samples(unidentified)))
            }
        }
        return entries
    }

    /// 3 carátulas al azar del género. El sorteo depende de `samplesSeed`, así que no cambian
    /// en cada redibujado: solo al abrir la app y cada 5 minutos (ver startSamplesRotation).
    private func samples(_ list: [Movie], excluding used: Set<String> = []) -> [Movie] {
        let seed = samplesSeed
        func score(_ m: Movie) -> UInt64 {
            var h: UInt64 = 0xcbf29ce484222325 ^ seed
            for b in m.id.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
            return h
        }
        let shuffled = list.filter { $0.posterPath != nil }.sorted { score($0) < score($1) }
        // Primero las que no han salido en otra tarjeta; si no hay bastantes, se completa con el resto.
        let fresh = shuffled.filter { !used.contains($0.id) }
        let rest = shuffled.filter { used.contains($0.id) }
        return Array((fresh + rest).prefix(3))
    }

    /// Nuevo sorteo de carátulas de los géneros cada 5 minutos, con un fundido suave.
    private func startSamplesRotation() {
        samplesTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(.easeInOut(duration: 1.0)) {
                    self.genreEntriesCache = nil
                    self.samplesSeed = UInt64.random(in: 0...UInt64.max)
                }
            }
        }
    }

    func title(for filter: GenreFilter) -> String {
        switch filter {
        case .all: return "Todas las películas"
        case .unidentified: return "Sin identificar"
        case .genre(let g): return g
        case .folder(let f): return f
        case .search(let q): return "Búsqueda: «\(q)»"
        }
    }

    // MARK: - Búsqueda

    /// Pelis que contienen TODAS las palabras buscadas (sin tildes ni mayúsculas) en su título
    /// (el tuyo, el de TMDB o el original), carpeta, año, director o reparto.
    func searchResults(_ query: String) -> [Movie] {
        let key = query.trimmingCharacters(in: .whitespaces)
        if let cached = searchCache[key] { return cached }
        let words = Self.fold(key).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        // Texto de búsqueda de cada peli, preparado una sola vez.
        if searchIndex.isEmpty {
            for m in allMovies { searchIndex[m.id] = Self.fold(Self.searchableText(m)) }
        }
        let matches = allMovies.filter { m in
            let haystack = searchIndex[m.id] ?? ""
            return words.allSatisfy { haystack.contains($0) }
        }
        let sorted = matches.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        if searchCache.count > 50 { searchCache.removeAll() }   // no acumular búsquedas sin fin
        searchCache[key] = sorted
        return sorted
    }

    private static func searchableText(_ m: Movie) -> String {
        var parts: [String] = [m.displayTitle, m.guessedTitle]
        if let info = m.info {
            parts.append(info.title)
            parts.append(info.originalTitle)
            if let d = info.director { parts.append(d) }
            parts.append(info.cast.joined(separator: " "))
        }
        if let folder = m.relativePath.split(separator: "/").dropLast().last { parts.append(String(folder)) }
        if let y = m.displayYear { parts.append(String(y)) }
        if let e = m.edition { parts.append(e) }
        return parts.joined(separator: " ")
    }

    static func fold(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
            // Puntos y apóstrofos entre letras, fuera sin dejar hueco: «D.A.R.Y.L.» → «daryl», «Ocean's» → «oceans».
            .replacingOccurrences(of: #"(?<=\p{L})[.'’](?=\p{L})"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^\p{L}\p{N} ]"#, with: " ", options: .regularExpression)
    }

    /// Quita el cursor del buscador (si no, Esc / ⌫ / flechas se quedarían en él tras salir de la pantalla).
    func releaseTextFocus() {
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    /// Enter en el buscador: abre los resultados en el carrusel.
    func openSearchResults() {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !searchResults(q).isEmpty else { return }
        releaseTextFocus()
        // Todos los cambios juntos, en una sola transición (ver openGenre).
        withAnimation(.easeInOut(duration: 0.35)) {
            filter = .search(q)
            carouselIndex = 0
            screen = .carousel
        }
    }

    /// Clic en un resultado: abre su ficha (con «anterior / siguiente» dentro de los resultados).
    func openSearchResult(_ movie: Movie) {
        KeyLog.write("[tiempo] abrir ficha desde búsqueda: \(movie.displayTitle)")
        releaseTextFocus()
        let q = searchText.trimmingCharacters(in: .whitespaces)
        let index = searchResults(q).firstIndex(where: { $0.id == movie.id }) ?? 0
        withAnimation(.easeInOut(duration: 0.3)) {
            filter = .search(q)
            carouselIndex = index
            searchSelection = index      // al volver, la seleccionada es la que abriste
            detailOrigin = .genres       // al volver, a los resultados de la búsqueda
            screen = .detail
        }
    }

    /// ⌘F: va a la pantalla principal y pone el cursor en el buscador.
    func focusSearch() {
        if screen == .carousel || screen == .detail {
            withAnimation(.easeInOut(duration: 0.3)) { screen = .genres }
        }
        searchFocusRequest += 1
    }

    // MARK: - Navegación

    func openGenre(_ entry: GenreEntry) {
        releaseTextFocus()
        // Todos los cambios dentro de la misma transición. Antes el género y la posición se
        // cambiaban fuera y la pantalla dentro de la animación: justo en esos cambios «hacia
        // delante» macOS dejaba a veces la pantalla sin pintar hasta la siguiente tecla.
        withAnimation(.easeInOut(duration: 0.35)) {
            filter = entry.filter
            carouselIndex = 0
            screen = .carousel
        }
    }

    func openDetail(at index: Int? = nil) {
        KeyLog.write("[tiempo] abrir ficha desde carrusel")
        let target = index ?? carouselIndex
        guard carouselMovies.indices.contains(target) else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            carouselIndex = target
            detailOrigin = .carousel
            screen = .detail
        }
    }

    func goBack() {
        withAnimation(.easeInOut(duration: 0.3)) {
            switch screen {
            case .player: break                    // se gestiona en stopEmbedded()
            case .detail: screen = detailOrigin
            case .carousel: screen = .genres
            case .genres: searchText = ""          // Esc en la pantalla principal borra la búsqueda
            default: break
            }
        }
    }

    func selectCarousel(_ index: Int) {
        let count = carouselMovies.count
        guard count > 0 else { return }
        let clamped = min(max(index, 0), count - 1)
        guard clamped != carouselIndex else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { carouselIndex = clamped }
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handleKey(event) }
            if handled { Self.wakeRunLoop() }
            return handled ? nil : event
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handleScroll(event) }
            return handled ? nil : event
        }
        // Doble clic en la barra de título → pantalla completa propia (en vez del «zoom» de macOS).
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                if WindowManager.shared.handleDoubleClick(event) { return true }
                Self.releaseTextFocusIfClickedOutside(event)
                return false                       // el clic sigue su camino (p. ej. abrir el género)
            }
            return handled ? nil : event
        }
    }

    /// Un clic fuera del campo de texto que tiene el cursor (el buscador) hace que lo suelte.
    private static func releaseTextFocusIfClickedOutside(_ e: NSEvent) {
        guard let w = e.window, let editor = w.firstResponder as? NSTextView, editor.isFieldEditor,
              let field = editor.delegate as? NSView else { return }
        let frame = field.convert(field.bounds, to: nil).insetBy(dx: -6, dy: -6)
        if !frame.contains(e.locationInWindow) { w.makeFirstResponder(nil) }
    }

    /// Deslizar con dos dedos (trackpad) o la rueda del ratón mueve el carrusel.
    /// En la ficha, solo el deslizamiento horizontal (el vertical sigue moviendo la sinopsis).
    private func handleScroll(_ e: NSEvent) -> Bool {
        guard screen == .carousel || screen == .detail else { return false }
        if showSettings || fixMovie != nil || editTitleMovie != nil || alert != nil { return false }

        let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
        let horizontal = abs(dx) >= abs(dy)
        if screen == .detail && !horizontal { return false }

        // Un gesto nuevo empieza desde cero.
        if e.phase == .began || e.phase == .mayBegin { scrollAccumulator = 0 }

        let precise = e.hasPreciseScrollingDeltas            // trackpad / Magic Mouse
        var delta = horizontal ? dx : dy
        if !precise { delta *= 12 }                            // rueda clásica: cada clic, un paso
        let threshold: CGFloat = precise ? 55 : 10

        scrollAccumulator += delta
        // Límite para que un golpe muy fuerte no salte decenas de carátulas de golpe.
        scrollAccumulator = max(-threshold * 2, min(threshold * 2, scrollAccumulator))

        if abs(scrollAccumulator) >= threshold, Date().timeIntervalSince(lastScrollStep) > 0.07 {
            // Dedos hacia la izquierda (contenido hacia la izquierda) → siguiente carátula.
            let step = scrollAccumulator < 0 ? 1 : -1
            selectCarousel(carouselIndex + step)
            scrollAccumulator += step > 0 ? threshold : -threshold
            lastScrollStep = Date()
        }
        if e.momentumPhase == .ended || (e.phase == .ended && e.momentumPhase == []) {
            scrollAccumulator = 0
        }
        return true
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        KeyLog.write("tecla \(e.keyCode) rep=\(e.isARepeat) pantalla=\(screen) foco=\(NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "sin ventana activa") desdeCambio=\(String(format: "%.2f", Date().timeIntervalSince(lastScreenChange)))")
        // ⌘⇧F: atajo alternativo de pantalla completa (además de ⌃⌘F).
        if e.modifierFlags.contains([.command, .shift]), !e.modifierFlags.contains(.control),
           e.charactersIgnoringModifiers?.lowercased() == "f" {
            WindowManager.shared.toggle()
            return true
        }
        if e.modifierFlags.contains(.command) { return false }
        if showSettings || fixMovie != nil || editTitleMovie != nil || alert != nil { return false }
        // Si el cursor está en un campo de texto (buscador, ajustes…), las teclas son para él.
        // Excepción: fuera de la pantalla principal el buscador no se ve, así que se suelta el cursor.
        let hasQuery = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        // Tabulador (o ⇧Tab) con el cursor en el buscador: sale de él (a los resultados o géneros).
        if e.keyCode == 48, NSApp.keyWindow?.firstResponder is NSText, screen == .genres {
            releaseTextFocus()
            return true
        }
        if NSApp.keyWindow?.firstResponder is NSText {
            let navigationKeys: Set<UInt16> = [123, 124, 125, 126, 36, 76, 53]   // flechas, Enter, Esc
            if screen == .carousel || screen == .detail {
                releaseTextFocus()
            } else if screen == .genres && hasQuery {
                // Escribiendo en el buscador: Enter abre la peli seleccionada; ↓ baja a los resultados.
                switch e.keyCode {
                case 36, 76: Task { @MainActor in self.openSelectedSearchResult() }; return true
                case 125: releaseTextFocus(); return true
                default: return false                       // el resto de teclas, para escribir
                }
            } else if screen == .genres && navigationKeys.contains(e.keyCode) {
                // macOS pone solo el cursor en el buscador al abrir/volver a la ventana; si está
                // vacío, las flechas y Enter son para los géneros (antes «había que darle dos veces»).
                releaseTextFocus()
            } else {
                return false
            }
        }
        // Tab en la pantalla principal (sin el cursor en el buscador): ir al buscador.
        if e.keyCode == 48, screen == .genres {
            focusSearch()
            return true
        }
        if screen == .welcome { return false }
        KeyLog.write("key=\(e.keyCode) repeat=\(e.isARepeat) screen=\(screen) genre=\(genreIndex) idx=\(carouselIndex)")

        // Reproductor integrado: sus propias teclas.
        if screen == .player { return handlePlayerKey(e) }

        // Enter / Esc / espacio: ignorar si se mantienen pulsados o si llegan justo tras cambiar de pantalla.
        if [36, 76, 53, 49, 51].contains(e.keyCode) {
            if e.isARepeat || Date().timeIntervalSince(lastScreenChange) < 0.35 { return true }
        }

        // Esc en los géneros, sin nada escrito en el buscador y a pantalla completa: salir de ella.
        if e.keyCode == 53, screen == .genres, WindowManager.shared.isFullScreen,
           searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            WindowManager.shared.exit()
            return true
        }

        switch e.keyCode {
        case 123: move(-1, vertical: false); return true          // ←
        case 124: move(1, vertical: false); return true           // →
        case 125: move(1, vertical: true); return true            // ↓
        case 126: move(-1, vertical: true); return true           // ↑
        case 36, 76: Task { @MainActor in self.activate() }; return true      // Enter (tras procesar la tecla)
        case 49: if screen != .genres { Task { @MainActor in self.activate() }; return true } // espacio
        case 53, 51: Task { @MainActor in self.goBack() }; return true        // Esc o ⌫: volver atrás
        default: break
        }

        if screen == .carousel, let ch = e.charactersIgnoringModifiers?.lowercased().first, ch.isLetter || ch.isNumber {
            jump(to: ch)
            return true
        }
        // En la ficha: A cambia el audio, S los subtítulos.
        if screen == .detail, let ch = e.charactersIgnoringModifiers?.lowercased().first {
            if ch == "a" { cycleAudio(); return true }
            if ch == "s" { cycleSubtitle(); return true }
            if ch == "c", let m = currentMovie { toggleCover(m); return true }
        }
        return false
    }

    /// Teclas del reproductor integrado.
    private func handlePlayerKey(_ e: NSEvent) -> Bool {
        embedded.pokeControls()
        switch e.keyCode {
        case 49, 36, 76:                                            // espacio / Enter: pausa
            if !e.isARepeat { embedded.togglePause() }
        case 123: embedded.jump(seconds: -10)                       // ←
        case 124: embedded.jump(seconds: 10)                        // →
        case 125: embedded.jump(seconds: -60)                       // ↓
        case 126: embedded.jump(seconds: 60)                        // ↑
        case 53, 51:                                                // Esc / ⌫: volver a la ficha
            if !e.isARepeat && Date().timeIntervalSince(lastScreenChange) > 0.35 { stopEmbedded() }
        default:
            switch e.charactersIgnoringModifiers?.lowercased().first {
            case "a": embedded.cycleAudio()
            case "s": embedded.cycleSubtitle()
            default: return false
            }
        }
        return true
    }

    private func move(_ delta: Int, vertical: Bool) {
        switch screen {
        case .genres:
            // Con una búsqueda en marcha, las flechas recorren los resultados.
            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                moveSearchSelection(delta, vertical: vertical)
                return
            }
            let count = genreEntries.count
            guard count > 0 else { return }
            let step = vertical ? delta * genreColumns : delta
            let next = min(max(genreIndex + step, 0), count - 1)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { genreIndex = next }
        case .carousel, .detail:
            if !vertical { selectCarousel(carouselIndex + delta) }
        case .welcome, .player:
            break
        }
    }

    private func activate() {
        switch screen {
        case .genres:
            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty { openSelectedSearchResult(); return }
            let entries = genreEntries
            if entries.indices.contains(genreIndex) { openGenre(entries[genreIndex]) }
        case .carousel:
            openDetail()
        case .detail:
            if let m = currentMovie { play(m) }
        case .welcome, .player:
            break
        }
    }

    private func jump(to ch: Character) {
        let list = carouselMovies
        if let i = list.firstIndex(where: { $0.displayTitle.lowercased().folding(options: .diacriticInsensitive, locale: nil).first == ch }) {
            selectCarousel(i)
        }
    }

    // MARK: - Reproducción

    /// `fromStart`: en el reproductor integrado, empezar desde el principio aunque hubiera posición guardada.
    func play(_ movie: Movie, fromStart: Bool = false) {
        guard let root = db?.rootPath else { return }
        let url = URL(fileURLWithPath: root).appendingPathComponent(movie.relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            alert = AppAlert(
                title: "No encuentro la película",
                message: "No se puede acceder a «\(movie.fileName)». Comprueba que el NAS está encendido y conectado.",
                offersConnect: db?.remountURL != nil
            )
            return
        }
        // Reproductor integrado (los DVD siguen yendo a VLC, que maneja sus menús).
        if PlaybackSettings.useEmbedded && !movie.isDVD {
            playEmbedded(movie, url: url, fromStart: fromStart)
            return
        }
        Player.play(url, isDVD: movie.isDVD, extraArgs: playbackArgs(for: movie),
                    onError: { [weak self] message in
                        self?.alert = AppAlert(title: "No se pudo reproducir", message: message)
                    },
                    onFinished: { [weak self] in
                        // Al volver de VLC la ventana puede quedarse con una imagen antigua (la
                        // transición se quedó a medias mientras estaba oculta): se redibuja entera.
                        self?.returnedFromPlayer()
                    })
        playbackPending = true
    }

    // MARK: - Reproductor integrado

    private func playEmbedded(_ movie: Movie, url: URL, fromStart: Bool) {
        // Pantalla completa propia durante la peli (se quita al volver si la pusimos nosotros).
        if !WindowManager.shared.isFullScreen {
            WindowManager.shared.enter()
            enteredFullScreenForPlayback = true
        }
        playingMovieID = movie.id
        embedded.onFinished = { [weak self] failed in
            guard let self else { return }
            self.stopEmbedded(finished: true)
            if failed {
                self.alert = AppAlert(title: "No se pudo reproducir",
                                      message: "El reproductor integrado no ha podido abrir «\(movie.fileName)». Puedes probar con VLC en Ajustes → Reproducción.")
            }
        }
        withAnimation(.easeInOut(duration: 0.3)) { screen = .player }
        let startAt = fromStart ? nil : movie.resumeSeconds
        // Pistas: las elegidas en la ficha o, si aún no se han leído, las preferidas.
        if tracksMovieID == movie.id {
            embedded.play(url: url, audioTrack: selectedAudio, subtitleTrack: selectedSubtitle, startAt: startAt)
            return
        }
        // Leerlas del NAS puede tardar segundos (si los discos están parados): se hace aparte,
        // sin congelar la app, y la peli arranca en cuanto se sepan.
        let request = UUID()
        playRequest = request
        Task {
            let t = await Task.detached(priority: .userInitiated) { MKVReader.tracks(at: url) }.value
            guard self.playRequest == request, self.screen == .player else { return }   // ya saliste
            self.embedded.play(url: url, audioTrack: t.flatMap(PlaybackSettings.defaultAudio),
                               subtitleTrack: t.flatMap(PlaybackSettings.defaultSubtitle), startAt: startAt)
        }
    }
    private var playRequest: UUID?

    /// Sale del reproductor integrado: guarda por dónde ibas y vuelve a la ficha.
    func stopEmbedded(finished: Bool = false) {
        guard screen == .player else { return }
        playRequest = nil                     // si aún se estaban leyendo las pistas, ya no arranca
        let seconds = embedded.currentSeconds, length = embedded.lengthSeconds
        embedded.stop()
        // Si sales antes de que la peli llegue a arrancar, se respeta por dónde ibas.
        if finished || seconds > 0 { saveResume(seconds: finished ? nil : seconds, length: length) }
        if enteredFullScreenForPlayback {
            WindowManager.shared.exit()
            enteredFullScreenForPlayback = false
        }
        withAnimation(.easeInOut(duration: 0.3)) { screen = .detail }
    }

    /// Guarda el minuto por el que ibas si la peli está a medias: más de 1 minuto visto y sin
    /// llegar al final (95 %). Si no, la borra (vista entera o apenas empezada).
    private func saveResume(seconds: Double?, length: Double?) {
        guard let id = playingMovieID, let i = db?.movies.firstIndex(where: { $0.id == id }) else { return }
        var value: Double? = nil
        if let s = seconds, s > 60 {
            if let length, s > length * 0.95 { value = nil } else { value = s }
        }
        db?.movies[i].resumeSeconds = value
        save()
    }

    /// Se llama al cerrar la app: si había una peli en marcha, se guarda por dónde iba.
    func saveResumeOnQuit() {
        if screen == .player { saveResume(seconds: embedded.currentSeconds, length: embedded.lengthSeconds) }
    }

    /// Se llama al volver de VLC, tanto si se cerró como si se volvió a ClaudeFilms con ⌘Tab o un clic.
    func returnedFromPlayer() {
        guard playbackPending else { return }
        playbackPending = false
        KeyLog.write("[VLC] ClaudeFilms se redibuja al volver (pantalla=\(screen))")
        uiRefresh += 1
        // Si estaba a pantalla completa antes de reproducir, vuelve a estarlo (tras asentarse el escritorio).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            Player.restoreFullScreenIfNeeded()
        }
    }

    private func watchAppActivation() {
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // Se espera un instante a que macOS termine de cambiar de espacio.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                MainActor.assumeIsolated {
                    WindowManager.shared.refitIfNeeded()
                    self.returnedFromPlayer()
                }
            }
        }
    }

    // MARK: - Audio y subtítulos

    /// Lee las pistas del archivo (solo la cabecera) y preselecciona según las preferencias.
    func loadTracks(for movie: Movie) async {
        guard let root = db?.rootPath else { return }
        let url = URL(fileURLWithPath: root).appendingPathComponent(movie.relativePath)
        let tracks = await Task.detached(priority: .userInitiated) { MKVReader.tracks(at: url) }.value
        guard currentMovie?.id == movie.id else { return }    // el usuario ya se ha movido a otra peli
        tracksMovieID = movie.id
        self.tracks = tracks
        selectedAudio = tracks.flatMap(PlaybackSettings.defaultAudio)
        selectedSubtitle = tracks.flatMap(PlaybackSettings.defaultSubtitle)
    }

    func cycleAudio() {
        guard let list = tracks?.audio, !list.isEmpty else { return }
        selectedAudio = ((selectedAudio ?? -1) + 1) % list.count
    }

    /// Recorre: sin subtítulos → pista 0 → pista 1 → … → sin subtítulos.
    func cycleSubtitle() {
        guard let list = tracks?.subtitles, !list.isEmpty else { return }
        if let s = selectedSubtitle { selectedSubtitle = s + 1 < list.count ? s + 1 : nil } else { selectedSubtitle = 0 }
    }

    /// Opciones de VLC para la pista de audio y los subtítulos elegidos.
    private func playbackArgs(for movie: Movie) -> [String] {
        if tracksMovieID == movie.id, let tracks {
            var args: [String] = []
            if let a = selectedAudio, !tracks.audio.isEmpty { args.append("--audio-track=\(a)") }
            if let s = selectedSubtitle { args.append("--sub-track=\(s)") } else { args.append("--no-spu") }
            return args
        }
        // Archivos sin pistas legibles (AVI, MP4, DVD…): se indica el idioma preferido.
        var args: [String] = []
        switch PlaybackSettings.audio {
        case .spa: args.append("--audio-language=spa,es")
        case .eng: args.append("--audio-language=eng,en")
        case .original: break
        }
        switch PlaybackSettings.subtitles {
        case .none: args.append("--no-spu")
        case .forced: break
        case .spa: args.append("--sub-language=spa,es")
        case .eng: args.append("--sub-language=eng,en")
        }
        return args
    }

    func connectNAS() {
        if let s = db?.remountURL, let url = URL(string: s) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Registro de teclas para diagnóstico (solo si existe el archivo teclas.log en la carpeta de datos).
enum KeyLog {
    static let url = AppPaths.support.appendingPathComponent("teclas.log")
    static func write(_ line: String) {
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        h.seekToEndOfFile()
        let stamp = String(format: "%.3f", Date().timeIntervalSince1970)
        h.write(Data("\(stamp) \(line)\n".utf8))
    }
}
