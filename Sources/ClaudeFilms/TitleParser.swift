import Foundation

/// Limpia nombres de archivo/carpeta ("Rogue.One.2016.1080p.BluRay.x264-SPARKS")
/// para obtener un título buscable ("Rogue One") y el año (2016).
enum TitleParser {
    private static let junk: Set<String> = [
        "1080p", "1080", "720p", "720", "2160p", "480p", "4k", "uhd", "bluray", "blu-ray", "bdrip", "brrip",
        "bdremux", "remux", "hdrip", "dvdrip", "dvdscr", "webrip", "web-dl", "webdl", "hdtv", "x264", "x265",
        "h264", "h265", "hevc", "avc", "vc1", "xvid", "divx", "dts", "dts-hd", "dtshd", "ac3", "aac", "truehd",
        "dd5", "dual", "multi", "multisub", "multisubs", "multilang", "subs", "vose", "vos", "castellano",
        "spanish", "microhd", "fullbluray", "fullhd", "hdteam", "yify", "sparks", "extended", "unrated",
        "remastered", "proper", "repack", "limited", "remake", "theatrical", "theatregical", "atmos", "10bit",
        "hdr", "mkvrg", "dvd5", "dvd9", "bdrip-1080p", "mkv"
    ]

    private static let ignoredFolders: Set<String> = ["cortos", "extras", "extra", "video_ts", "subs", "subtitulos", "bonus"]

    static func clean(_ raw: String) -> (title: String, year: Int?) {
        // Unifica las tildes: el NAS (SMB) puede dar "o" + tilde por separado (NFD).
        var s = raw.precomposedStringWithCanonicalMapping
        var year: Int?

        // 1. Año entre paréntesis o corchetes: "Titanic (1997) [BR]" → corta ahí.
        if let m = s.range(of: #"[\(\[]\s*(19[2-9]\d|20[0-3]\d)\s*[\)\]]"#, options: .regularExpression) {
            year = Int(s[m].filter(\.isNumber))
            s = String(s[..<m.lowerBound])
        }

        // 2. Webs y etiquetas pegadas.
        s = s.replacingOccurrences(of: #"(?i)(www\.)?[a-z0-9-]+\.(com|net|org|tv|to|es)\b"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)m?(1080|720|2160)p?\b"#, with: " ", options: .regularExpression)

        // 3. Grupos entre corchetes o paréntesis (también sin cerrar).
        s = s.replacingOccurrences(of: #"\[[^\]]*\]?"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\([^\)]*\)?"#, with: " ", options: .regularExpression)

        // 4. Puntos y guiones bajos usados como separadores.
        s = s.replacingOccurrences(of: "_", with: " ")
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        let dots = trimmed.filter { $0 == "." }.count
        let spaces = trimmed.filter { $0 == " " }.count
        if dots > spaces { s = s.replacingOccurrences(of: ".", with: " ") }

        // 5. Recorre palabras y corta en el año o en la primera etiqueta técnica.
        let tokens = s.split(separator: " ").map(String.init)
        var kept: [String] = []
        for tok in tokens {
            let low = tok.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-,;:!.[]()"))
            if !kept.isEmpty {
                if let y = Int(low), (1920...2039).contains(y) {
                    if year == nil { year = y }
                    break
                }
                if junk.contains(low) { break }
                if low.range(of: #"^(x26[45]|h26[45]|\d\.\d|dts.*|bdrip.*|brrip.*|dvdrip.*|hdrip.*|webrip.*|web-dl.*|blu-?ray.*|fullbluray.*|microhd.*|hdteam.*|dual[+\-.].*|www.*)$"#, options: .regularExpression) != nil { break }
            }
            kept.append(tok)
        }

        var title = kept.joined(separator: " ")
        title = title.replacingOccurrences(of: #"(?i)\s+by\s+\S+$"#, with: "", options: .regularExpression)   // "… by Maverick"
        title = title.replacingOccurrences(of: #"(?i)^ESDLA\b"#, with: "El Señor de los Anillos", options: .regularExpression)
        title = title.replacingOccurrences(of: #"(?<=\S)-\d{1,2}$"#, with: "", options: .regularExpression)
        title = title.replacingOccurrences(of: #"^0\d\s+"#, with: "", options: .regularExpression)
        title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " -_.,·").union(.whitespacesAndNewlines))
        // "TITANIC" → "Titanic", "2 GUNS" → "2 Guns" (solo si está todo en mayúsculas).
        if title.contains(where: \.isLetter), title == title.uppercased() {
            title = title.capitalized(with: Locale(identifier: "es_ES"))
            // Los números romanos se quedan en mayúsculas: "Iron Man Ii" → "Iron Man II" (no la 1ª palabra).
            let roman: Set<String> = ["ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "i"]
            var words = title.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            for i in words.indices where i > 0 {
                let core = words[i].trimmingCharacters(in: .punctuationCharacters)
                if roman.contains(core.lowercased()) { words[i] = words[i].replacingOccurrences(of: core, with: core.uppercased()) }
            }
            title = words.joined(separator: " ")
        }
        // Si no queda nada (nombre entero entre corchetes), se devuelve vacío y se usa la carpeta.
        return (title, year)
    }

    /// Consultas a probar en orden: nombre del archivo, carpeta de la peli, carpeta superior.
    /// `excludedFolders`: rutas relativas de carpetas que contienen varias películas (sagas);
    /// su nombre no sirve para identificar una peli concreta y no se usa.
    static func queries(relativePath: String, isDVD: Bool, excludedFolders: Set<String> = []) -> [(title: String, year: Int?)] {
        var comps = relativePath.split(separator: "/").map(String.init)
        guard let last = comps.popLast() else { return [] }

        // 1º la carpeta inmediatamente superior a la película (el nombre que pusiste tú),
        // 2º el nombre del archivo. Nunca carpetas más arriba (género, saga…).
        // La carpeta se salta si es la de género o si contiene varias películas.
        var rawNames: [String] = []
        let parentUsable: Bool = {
            guard comps.count >= 2, let parent = comps.last else { return false }   // con 1 sería el género
            return !ignoredFolders.contains(parent.lowercased())
                && !excludedFolders.contains(comps.joined(separator: "/"))
        }()

        if isDVD {
            if last.uppercased() != "VIDEO_TS" {
                rawNames.append(last)                     // la propia carpeta del DVD
            } else if parentUsable, let parent = comps.last {
                rawNames.append(parent)                   // carpeta que contiene VIDEO_TS
            }
        } else {
            if parentUsable, let parent = comps.last { rawNames.append(parent) }
            rawNames.append((last as NSString).deletingPathExtension)
        }

        var parsed = rawNames.map(clean)
        let anyYear = parsed.compactMap(\.year).first
        parsed = parsed.map { ($0.title, $0.year ?? anyYear) }

        var seen = Set<String>()
        var result: [(title: String, year: Int?)] = []
        for p in parsed {
            let key = p.title.lowercased()
            if key.count < 2 || seen.contains(key) { continue }
            seen.insert(key)
            result.append(p)
        }
        return result
    }

    /// Versión o edición indicada en el nombre del archivo o de su carpeta
    /// ("Theatregical Version" → "Versión cines", "Version.Extendida" → "Versión extendida"…).
    static func edition(relativePath: String) -> String? {
        let comps = relativePath.split(separator: "/").suffix(2).joined(separator: " ")
        var s = comps.precomposedStringWithCanonicalMapping.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "es"))
        s = s.replacingOccurrences(of: #"[´'’]"#, with: "", options: .regularExpression)
        s = " " + s.replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression) + " "
        let rules: [(String, String)] = [
            (#" scratch ?free "#, "Scratch Free"),
            (#" (directors? cut|montaje del director|version del director) "#, "Montaje del director"),
            (#" (extended|extendida|version extendida|extended edition|extended cut) "#, "Versión extendida"),
            (#" (theatrical|theatregical|version cines|version de cines|cines) "#, "Versión cines"),
            (#" (ultimate cut|ultimate edition) "#, "Ultimate"),
            (#" (unrated|sin censura) "#, "Sin censura"),
            (#" (remastered|remasterizada) "#, "Remasterizada"),
            (#" imax "#, "IMAX"),
            (#" (special edition|edicion especial) "#, "Edición especial"),
        ]
        for (pattern, label) in rules where s.range(of: pattern, options: .regularExpression) != nil {
            return label
        }
        return nil
    }

    /// "@THRILLER, SUSPENSE y TERROR" → "Thriller, suspense y terror"; "@ACCION" → "Acción".
    static func folderGenre(relativePath: String) -> String {
        let comps = relativePath.split(separator: "/").map(String.init)
        guard comps.count >= 3 else { return "" }
        var g = comps[0]
        while g.hasPrefix("@") || g.hasPrefix(" ") { g.removeFirst() }
        g = g.lowercased()
        let accents = ["accion": "acción", "animacion": "animación", "ficcion": "ficción",
                       "belica": "bélica", "musica": "música", "fantasia": "fantasía", "pelicula": "película"]
        g = g.split(separator: " ", omittingEmptySubsequences: false).map { word -> String in
            let w = String(word)
            let core = w.trimmingCharacters(in: .punctuationCharacters)
            guard let fixed = accents[core] else { return w }
            return w.replacingOccurrences(of: core, with: fixed)
        }.joined(separator: " ")
        return g.prefix(1).uppercased() + g.dropFirst()
    }
}
