import Foundation

/// Información descargada de TMDB para una película.
struct MovieInfo: Codable, Hashable {
    var tmdbID: Int
    var title: String
    var originalTitle: String
    var overview: String
    var tagline: String?
    var releaseDate: String?
    var year: Int?
    var runtime: Int?
    var rating: Double?
    var genres: [String]
    var director: String?
    var cast: [String]
    var posterFile: String?     // nombre del archivo dentro de AppPaths.images
    var backdropFile: String?
}

/// Una película encontrada en la carpeta (un archivo de vídeo o una carpeta de DVD).
struct Movie: Codable, Identifiable, Hashable {
    var id: String { relativePath }

    var relativePath: String          // ruta relativa a la carpeta raíz de la biblioteca
    var folderGenre: String           // carpeta de primer nivel (informativo)
    var guessedTitle: String
    var guessedYear: Int?
    var isDVD: Bool
    var localCoverFile: String?       // copia local de la carátula jpg de la carpeta
    var info: MovieInfo?
    var manualMatch: Bool
    var lookupFailed: Bool
    var addedDate: Date
    var lookupNote: String? = nil     // por qué no se identificó automáticamente
    var customTitle: String? = nil    // título puesto a mano; manda sobre todo lo demás
    var coverChoice: String? = nil    // "mine" / "tmdb" elegido para esta peli; manda sobre Ajustes
    var resumeSeconds: Double? = nil  // por dónde ibas (segundos) en el reproductor integrado

    /// Estado de identificación: decide la marca que se ve y si «Actualizar» la vuelve a buscar.
    enum LookupStatus { case identified, manual, pending, notSearched }
    var status: LookupStatus {
        if info != nil { return manualMatch ? .manual : .identified }
        if lookupNote != nil || lookupFailed { return .pending }
        return .notSearched
    }

    /// Título que se muestra: el tuyo si lo has puesto; si no, el de TMDB o el de tu carpeta según Ajustes.
    var displayTitle: String {
        if let c = customTitle, !c.isEmpty { return c }
        return defaultTitle
    }

    /// Título que se mostraría sin título propio.
    var defaultTitle: String {
        TitleSettings.source == .folder ? guessedTitle : (info?.title ?? guessedTitle)
    }
    /// Versión indicada en el nombre del archivo ("Versión cines", "Scratch Free"…), si la hay.
    var edition: String? { TitleParser.edition(relativePath: relativePath) }
    var displayYear: Int? { info?.year ?? guessedYear }
    var fileName: String { (relativePath as NSString).lastPathComponent }

    /// Carátula que se muestra, según la preferencia de Ajustes. Las dos se conservan siempre.
    var posterPath: String? {
        let tmdb = info?.posterFile.map { AppPaths.images.appendingPathComponent($0).path }
        let local = localCoverFile.map { AppPaths.images.appendingPathComponent($0).path }
        // Elección hecha para esta peli concreta.
        if let choice = coverChoice.flatMap(CoverSource.init(rawValue:)) {
            return choice == .tmdb ? (tmdb ?? local) : (local ?? tmdb)
        }
        switch CoverSettings.source {
        case .tmdb:
            return tmdb ?? local
        case .mine:
            // Sagas: si tu jpg es el mismo para varias pelis, cada una usa su carátula de TMDB.
            if let f = localCoverFile, CoverSettings.tmdbForSagas,
               CoverSettings.sharedLocalCovers.contains(f), let tmdb {
                return tmdb
            }
            return local ?? tmdb
        }
    }

    /// ¿Tiene a la vez tu carátula y la de TMDB? (solo entonces tiene sentido elegir)
    var hasBothCovers: Bool { info?.posterFile != nil && localCoverFile != nil }

    /// Qué carátula se está mostrando ahora mismo.
    var shownCover: CoverSource? {
        guard let path = posterPath else { return nil }
        return path.hasSuffix(info?.posterFile ?? "\u{0}") ? .tmdb : .mine
    }

    var backdropPath: String? {
        if let f = info?.backdropFile { return AppPaths.images.appendingPathComponent(f).path }
        return posterPath
    }

    var runtimeText: String? {
        guard let r = info?.runtime, r > 0 else { return nil }
        let h = r / 60, m = r % 60
        return h > 0 ? "\(h) h \(m) min" : "\(m) min"
    }
}

/// La base de datos completa, guardada como XML (plist) en disco.
struct LibraryDatabase: Codable {
    var version: Int = 1
    var rootPath: String
    var remountURL: String?           // p. ej. smb://VIC-NAS._smb._tcp.local/Pelis
    var lastScan: Date?
    var movies: [Movie]
}

enum GenreFilter: Hashable {
    case all
    case genre(String)      // género de TMDB
    case folder(String)     // carpeta de primer nivel (tus géneros)
    case unidentified
    case search(String)     // resultados de búsqueda
}

/// De dónde sale el título que se muestra.
enum TitleSource: String, CaseIterable, Identifiable {
    case tmdb, folder
    var id: String { rawValue }
    var label: String { self == .tmdb ? "TMDB" : "Mis carpetas" }
}

enum TitleSettings {
    static var source: TitleSource =
        TitleSource(rawValue: UserDefaults.standard.string(forKey: "titleSource") ?? "") ?? .tmdb
}

/// Qué carátula se prefiere mostrar.
enum CoverSource: String, CaseIterable, Identifiable {
    case mine, tmdb
    var id: String { rawValue }
    var label: String { self == .mine ? "Mis carátulas" : "TMDB" }
}

/// Preferencias de carátulas (globales para que cada película sepa cuál mostrar).
enum CoverSettings {
    static var source: CoverSource =
        CoverSource(rawValue: UserDefaults.standard.string(forKey: "coverSource") ?? "") ?? .mine
    static var tmdbForSagas: Bool =
        UserDefaults.standard.object(forKey: "tmdbCoversForSagas") as? Bool ?? true
    /// Tus jpg que usan varias películas a la vez (la carátula de una carpeta de saga).
    static var sharedLocalCovers: Set<String> = []

    static func updateShared(_ movies: [Movie]) {
        var counts: [String: Int] = [:]
        for m in movies { if let f = m.localCoverFile { counts[f, default: 0] += 1 } }
        sharedLocalCovers = Set(counts.filter { $0.value > 1 }.keys)
    }
}

/// De dónde salen los géneros de la pantalla principal.
enum GenreSource: String, CaseIterable, Identifiable {
    case tmdb, folders
    var id: String { rawValue }
    var label: String { self == .tmdb ? "TMDB" : "Mis carpetas" }
}

struct GenreEntry: Identifiable {
    let filter: GenreFilter
    let name: String
    let count: Int
    let samples: [Movie]
    var id: String { name }
}

enum Screen {
    case welcome, genres, carousel, detail, player
}

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var offersConnect = false
}

enum AppPaths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("ClaudeFilms", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let database: URL = support.appendingPathComponent("biblioteca.xml")

    static let images: URL = {
        let url = support.appendingPathComponent("Imagenes", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
}

/// Hash estable (FNV-1a) para nombrar archivos de caché.
func stableHash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
    return String(h, radix: 16)
}
