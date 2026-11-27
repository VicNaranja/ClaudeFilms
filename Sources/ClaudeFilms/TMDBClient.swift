import Foundation

struct TMDBSearchResult: Decodable, Identifiable, Hashable {
    let id: Int
    let title: String
    let original_title: String?
    let release_date: String?
    let poster_path: String?
    let overview: String?
    let vote_count: Int?

    var year: Int? {
        guard let d = release_date, d.count >= 4 else { return nil }
        return Int(d.prefix(4))
    }
}

private struct TMDBSearchResponse: Decodable {
    let results: [TMDBSearchResult]
}

struct TMDBDetails: Decodable {
    struct Genre: Decodable { let name: String }
    struct Cast: Decodable { let name: String }
    struct Crew: Decodable { let name: String; let job: String? }
    struct Credits: Decodable { let cast: [Cast]; let crew: [Crew] }

    let id: Int
    let title: String
    let original_title: String?
    let overview: String?
    let tagline: String?
    let release_date: String?
    let runtime: Int?
    let vote_average: Double?
    let genres: [Genre]
    let poster_path: String?
    let backdrop_path: String?
    let credits: Credits?
}

enum TMDBError: LocalizedError {
    case invalidKey
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .invalidKey: return "La clave de TMDB no es válida."
        case .http(let code): return "TMDB respondió con un error (\(code))."
        }
    }
}

/// Cliente mínimo de la API de TMDB (acepta la clave v3 o el token de lectura v4).
struct TMDBClient: Sendable {
    let credential: String

    private var usesBearer: Bool { credential.count > 40 }

    private func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var comps = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = query
        if !usesBearer { items.append(URLQueryItem(name: "api_key", value: credential)) }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if usesBearer { req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization") }

        for attempt in 0..<4 {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200..<300: return data
            case 401: throw TMDBError.invalidKey
            case 429: try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_500_000_000)
            default: throw TMDBError.http(code)
            }
        }
        throw TMDBError.http(429)
    }

    func validate() async throws {
        _ = try await get("/configuration", [])
    }

    func search(_ query: String, year: Int?) async throws -> [TMDBSearchResult] {
        var items = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "language", value: "es-ES"),
            URLQueryItem(name: "include_adult", value: "false"),
        ]
        if let year { items.append(URLQueryItem(name: "year", value: String(year))) }
        let data = try await get("/search/movie", items)
        return try JSONDecoder().decode(TMDBSearchResponse.self, from: data).results
    }

    func details(_ id: Int, language: String = "es-ES") async throws -> TMDBDetails {
        let data = try await get("/movie/\(id)", [
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "append_to_response", value: "credits"),
        ])
        return try JSONDecoder().decode(TMDBDetails.self, from: data)
    }

    static func imageURL(_ path: String, size: String) -> URL {
        URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")!
    }

    func download(_ path: String, size: String, to dest: URL) async throws {
        if FileManager.default.fileExists(atPath: dest.path) { return }
        let (tmp, response) = try await URLSession.shared.download(from: Self.imageURL(path, size: size))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw TMDBError.http(0) }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    // MARK: - Alto nivel

    enum LookupOutcome {
        case sure(TMDBSearchResult)   // identificada con seguridad
        case doubtful(String)     // motivo de la duda
        case notFound
    }

    private enum Evaluation {
        case sure(TMDBSearchResult)
        case ambiguous(String)    // varias películas con el mismo título
        case noExact(String)      // hay resultados, pero ninguno se llama exactamente así
        case none
    }

    /// Modo estricto: solo da por buena una película si el título coincide exactamente
    /// (y el año, si se conoce) y no hay otra película con el mismo título que pueda ser.
    func lookup(_ movie: Movie, excludedFolders: Set<String> = []) async throws -> LookupOutcome {
        var ambiguousNote: String?
        var noExactNote: String?
        for q in TitleParser.queries(relativePath: movie.relativePath, isDVD: movie.isDVD, excludedFolders: excludedFolders) {
            switch try await evaluate(q.title, year: q.year) {
            case .sure(let r): return .sure(r)
            case .ambiguous(let note): if ambiguousNote == nil { ambiguousNote = note }
            case .noExact(let note): if noExactNote == nil { noExactNote = note }
            case .none: break
            }
        }
        if let note = ambiguousNote ?? noExactNote { return .doubtful(note) }
        return .notFound
    }

    private func evaluate(_ rawTitle: String, year: Int?) async throws -> Evaluation {
        // Los nombres del NAS pueden traer las tildes "separadas" (NFD); se unifican.
        let title = rawTitle.precomposedStringWithCanonicalMapping
        let target = Self.normalize(title)
        guard target.count >= 2 else { return .none }

        var results = try await search(title, year: year)
        // Año de rodaje ≠ año de estreno (p. ej. 1992 / 1993): se busca sin año y luego se exige ±1.
        if results.isEmpty, year != nil { results = try await search(title, year: nil) }
        // "Los Gremlins" → "Gremlins"
        if results.isEmpty, let stripped = Self.withoutArticle(title) { results = try await search(stripped, year: nil) }
        if results.isEmpty { return .none }

        func yearOK(_ r: TMDBSearchResult) -> Bool {
            guard let year else { return true }
            return r.year.map { abs($0 - year) <= 1 } ?? false
        }
        func votes(_ r: TMDBSearchResult) -> Int { r.vote_count ?? 0 }

        var exact = results.filter {
            (Self.normalize($0.title) == target || Self.normalize($0.original_title ?? "") == target) && yearOK($0)
        }
        exact.sort { votes($0) > votes($1) }

        let chosen: TMDBSearchResult
        if let top = exact.first {
            if exact.count > 1 {
                // Varias con el mismo título: solo es segura si una es muchísimo más conocida
                // (p. ej. 3.000 votos frente a 5); si no, hay duda (Batman 1989 / The Batman 2022).
                let second = votes(exact[1])
                if !(votes(top) >= 100 && Double(second) <= Double(votes(top)) * 0.05) {
                    let years = exact.prefix(4).compactMap { $0.year.map(String.init) }.joined(separator: ", ")
                    return .ambiguous("Hay \(exact.count) películas llamadas «\(top.title)» (\(years)\(exact.count > 4 ? "…" : "")).")
                }
            }
            chosen = top
        } else {
            // Título con subtítulo: «Ice Age 3» → «Ice Age 3: El origen de los dinosaurios».
            // Solo vale si es la ÚNICA que encaja así, es una peli conocida y el título tiene 2+ palabras.
            let withSubtitle = results.filter {
                (Self.hasSubtitle($0.title, base: target) || Self.hasSubtitle($0.original_title ?? "", base: target)) && yearOK($0)
            }
            guard withSubtitle.count == 1, votes(withSubtitle[0]) >= 300,
                  target.split(separator: " ").count >= 2 else {
                let yearText = year.map { " de \($0)" } ?? ""
                return .noExact("Ninguna película\(yearText) en TMDB se llama exactamente «\(title)».")
            }
            chosen = withSubtitle[0]
        }

        // Trampa típica: el título coincide con una peli poco conocida, pero hay otra MUCHO más
        // conocida con un título parecido (Terminator II → «Shocking Dark» frente a «Terminator 2:
        // El juicio final»; Tadeo Jones → el corto de 2004 frente a la película de 2012). Ahí hay duda.
        let rivals = results.filter {
            $0.id != chosen.id && yearOK($0)
                && (Self.containsWords(Self.normalize($0.title), target) || Self.containsWords(Self.normalize($0.original_title ?? ""), target))
        }
        if let bigger = rivals.max(by: { votes($0) < votes($1) }),
           votes(bigger) >= 100, votes(bigger) > max(votes(chosen), 1) * 6 {
            return .ambiguous("Puede ser «\(chosen.title)» (\(chosen.year.map(String.init) ?? "?")), pero hay otra más conocida: «\(bigger.title)» (\(bigger.year.map(String.init) ?? "?")).")
        }
        return .sure(chosen)
    }

    /// ¿Contiene `text` las palabras de `words` seguidas? ("las aventuras de tadeo jones" ⊃ "tadeo jones")
    static func containsWords(_ text: String, _ words: String) -> Bool {
        (" " + text + " ").contains(" " + words + " ")
    }

    static func withoutArticle(_ title: String) -> String? {
        let lower = title.lowercased()
        for article in ["el ", "la ", "los ", "las ", "the "] where lower.hasPrefix(article) {
            return String(title.dropFirst(article.count))
        }
        return nil
    }

    /// "La Jungla de Cristal" y "Jungla de cristal" se consideran el mismo título.
    static func normalize(_ s: String) -> String {
        var t = s.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "es"))
        t = t.replacingOccurrences(of: "&", with: " y ")
        t = t.replacingOccurrences(of: #"[^a-z0-9 ]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        for article in ["el ", "la ", "los ", "las ", "the ", "un ", "una "] where t.hasPrefix(article) {
            t = String(t.dropFirst(article.count))
            break
        }
        // Números romanos como números (no la primera palabra; la "i" solo al final): "ice age iii" → "ice age 3".
        let roman = ["ii": "2", "iii": "3", "iv": "4", "v": "5", "vi": "6", "vii": "7", "viii": "8", "ix": "9", "x": "10"]
        var words = t.split(separator: " ").map(String.init)
        for i in words.indices where i > 0 {
            if let n = roman[words[i]] { words[i] = n }
            else if words[i] == "i" && i == words.count - 1 { words[i] = "1" }
        }
        return words.joined(separator: " ")
    }

    /// ¿Es `title` igual a `base` seguido de un subtítulo ("Base: algo" o "Base - algo")?
    static func hasSubtitle(_ title: String, base: String) -> Bool {
        guard let sep = title.firstIndex(where: { $0 == ":" || $0 == "-" || $0 == "–" }) else { return false }
        return normalize(String(title[..<sep])) == base
    }

    /// Descarga ficha, carátula y fondo de una película concreta.
    func info(for id: Int) async throws -> MovieInfo {
        let d = try await details(id)
        var overview = d.overview ?? ""
        if overview.isEmpty, let en = try? await details(id, language: "en-US") {
            overview = en.overview ?? ""
        }

        var posterFile: String?
        if let p = d.poster_path {
            let name = "tmdb-\(id)-poster.jpg"
            if (try? await download(p, size: "w500", to: AppPaths.images.appendingPathComponent(name))) != nil { posterFile = name }
        }
        var backdropFile: String?
        if let b = d.backdrop_path {
            let name = "tmdb-\(id)-fondo.jpg"
            if (try? await download(b, size: "w1280", to: AppPaths.images.appendingPathComponent(name))) != nil { backdropFile = name }
        }

        let year = d.release_date.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil }
        return MovieInfo(
            tmdbID: d.id,
            title: d.title,
            originalTitle: d.original_title ?? d.title,
            overview: overview,
            tagline: (d.tagline?.isEmpty ?? true) ? nil : d.tagline,
            releaseDate: d.release_date,
            year: year,
            runtime: d.runtime,
            rating: d.vote_average,
            genres: d.genres.map(\.name),
            director: d.credits?.crew.first(where: { $0.job == "Director" })?.name,
            cast: Array((d.credits?.cast ?? []).prefix(6).map(\.name)),
            posterFile: posterFile,
            backdropFile: backdropFile
        )
    }
}
