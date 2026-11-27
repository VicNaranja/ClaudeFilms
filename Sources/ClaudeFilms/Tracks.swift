import Foundation

/// Una pista de audio o de subtítulos dentro del archivo de vídeo.
struct MediaTrack: Identifiable, Hashable {
    enum Kind { case audio, subtitle }
    let id: Int              // posición dentro de su tipo (0, 1, 2…): es lo que entiende VLC
    let kind: Kind
    let language: String     // código ISO 639-2 ("spa", "eng"…)
    let name: String?
    let codec: String
    let channels: Int?
    let isDefault: Bool
    let isForced: Bool

    var languageName: String { Languages.name(language) }

    /// "Español · Spanish AC3 5.1 @448 Kbps" o, sin nombre, "Español · AC3 5.1".
    var label: String {
        if let name, !name.isEmpty { return "\(languageName) · \(name)" }
        var parts = [languageName]
        let c = codec.replacingOccurrences(of: "A_", with: "").replacingOccurrences(of: "S_TEXT/", with: "")
        parts.append(c)
        if let ch = channels { parts.append(ch == 6 ? "5.1" : ch == 8 ? "7.1" : ch == 2 ? "estéreo" : "\(ch) canales") }
        if isForced { parts.append("forzados") }
        return parts.joined(separator: " · ")
    }

    /// Subtítulos "forzados": solo traducen carteles o diálogos en otro idioma.
    var looksForced: Bool {
        isForced || (name ?? "").lowercased().contains("forz") || (name ?? "").lowercased().contains("forced")
    }
}

struct MovieTracks: Equatable {
    var audio: [MediaTrack] = []
    var subtitles: [MediaTrack] = []
}

enum Languages {
    static func name(_ code: String) -> String {
        switch code.lowercased() {
        case "spa", "es", "esp": return "Español"
        case "eng", "en": return "Inglés"
        case "fre", "fra", "fr": return "Francés"
        case "ger", "deu", "de": return "Alemán"
        case "ita", "it": return "Italiano"
        case "por", "pt": return "Portugués"
        case "cat", "ca": return "Catalán"
        case "jpn", "ja": return "Japonés"
        case "kor", "ko": return "Coreano"
        case "chi", "zho", "zh": return "Chino"
        case "rus", "ru": return "Ruso"
        case "und", "": return "Idioma desconocido"
        default:
            return Locale(identifier: "es_ES").localizedString(forLanguageCode: code)?.capitalized ?? code
        }
    }
}

/// Lee las pistas de la cabecera de un MKV (solo los primeros megas; no modifica nada).
enum MKVReader {
    static func tracks(at url: URL) -> MovieTracks? {
        let ext = url.pathExtension.lowercased()
        guard ext == "mkv" || ext == "webm", let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 6 * 1024 * 1024) else { return nil }
        let buf = [UInt8](data)

        var result = MovieTracks()
        for seg in elements(buf, 0, buf.count) where seg.id == 0x18538067 {          // Segment
            for child in elements(buf, seg.start, seg.end) {
                if child.id == 0x1F43B675 { break }                                   // Cluster: fin de cabecera
                guard child.id == 0x1654AE6B else { continue }                         // Tracks
                for entry in elements(buf, child.start, child.end) where entry.id == 0xAE {
                    var type = 0, codec = "", lang = "eng", name: String?
                    var channels: Int?, isDefault = true, isForced = false
                    for f in elements(buf, entry.start, entry.end) {
                        let bytes = Array(buf[f.start..<f.end])
                        switch f.id {
                        case 0x83: type = Int(uint(bytes))
                        case 0x86: codec = text(bytes)
                        case 0x22B59C: lang = text(bytes)
                        case 0x536E: name = text(bytes)
                        case 0x88: isDefault = uint(bytes) != 0
                        case 0x55AA: isForced = uint(bytes) != 0
                        case 0xE1:
                            for a in elements(buf, f.start, f.end) where a.id == 0x9F {
                                channels = Int(uint(Array(buf[a.start..<a.end])))
                            }
                        default: break
                        }
                    }
                    if type == 2 {
                        result.audio.append(MediaTrack(id: result.audio.count, kind: .audio, language: lang, name: name,
                                                       codec: codec, channels: channels, isDefault: isDefault, isForced: isForced))
                    } else if type == 17 {
                        result.subtitles.append(MediaTrack(id: result.subtitles.count, kind: .subtitle, language: lang, name: name,
                                                           codec: codec, channels: nil, isDefault: isDefault, isForced: isForced))
                    }
                }
                return result
            }
        }
        return result.audio.isEmpty && result.subtitles.isEmpty ? nil : result
    }

    // MARK: - EBML

    private struct Element { let id: UInt64; let start: Int; let end: Int }

    private static func vint(_ buf: [UInt8], _ pos: Int, keepMarker: Bool) -> (value: UInt64, length: Int, unknown: Bool)? {
        guard pos < buf.count else { return nil }
        let first = buf[pos]
        var length = 1
        var mask: UInt8 = 0x80
        while length <= 8 && (first & mask) == 0 { mask >>= 1; length += 1 }
        guard length <= 8, pos + length <= buf.count else { return nil }
        var value = UInt64(keepMarker ? first : first & (mask &- 1))
        for i in 1..<length { value = (value << 8) | UInt64(buf[pos + i]) }
        let allOnes = (UInt64(1) << UInt64(7 * length)) - 1
        return (value, length, !keepMarker && value == allOnes)
    }

    private static func elements(_ buf: [UInt8], _ start: Int, _ end: Int) -> [Element] {
        var out: [Element] = []
        var pos = start
        while pos < end - 2 {
            guard let id = vint(buf, pos, keepMarker: true),
                  let size = vint(buf, pos + id.length, keepMarker: false) else { break }
            let dataStart = pos + id.length + size.length
            let dataEnd = size.unknown ? end : min(dataStart + Int(clamping: size.value), end)
            out.append(Element(id: id.value, start: dataStart, end: dataEnd))
            if size.unknown { break }
            pos = dataStart + Int(clamping: size.value)
        }
        return out
    }

    private static func uint(_ b: [UInt8]) -> UInt64 { b.reduce(0) { ($0 << 8) | UInt64($1) } }
    private static func text(_ b: [UInt8]) -> String {
        String(decoding: b, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
    }
}

// MARK: - Preferencias de reproducción

enum AudioPref: String, CaseIterable, Identifiable {
    case spa, eng, original
    var id: String { rawValue }
    var label: String {
        switch self { case .spa: return "Español"; case .eng: return "Inglés"; case .original: return "La del archivo" }
    }
}

enum SubtitlePref: String, CaseIterable, Identifiable {
    case none, forced, spa, eng
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Ninguno"; case .forced: return "Solo forzados"
        case .spa: return "Español"; case .eng: return "Inglés"
        }
    }
}

enum PlaybackSettings {
    /// Reproductor integrado (VLCKit) o VLC como app aparte.
    static var useEmbedded: Bool = UserDefaults.standard.object(forKey: "embeddedPlayer") as? Bool ?? true
    static var audio: AudioPref = AudioPref(rawValue: UserDefaults.standard.string(forKey: "audioPref") ?? "") ?? .spa
    static var subtitles: SubtitlePref = SubtitlePref(rawValue: UserDefaults.standard.string(forKey: "subtitlePref") ?? "") ?? .forced

    /// Pista de audio preseleccionada según la preferencia.
    static func defaultAudio(_ tracks: MovieTracks) -> Int? {
        guard !tracks.audio.isEmpty else { return nil }
        switch audio {
        case .spa, .eng:
            if let t = tracks.audio.first(where: { Languages.name($0.language) == Languages.name(audio.rawValue) }) { return t.id }
        case .original:
            break
        }
        return tracks.audio.first(where: \.isDefault)?.id ?? 0
    }

    /// Subtítulos preseleccionados (nil = sin subtítulos).
    static func defaultSubtitle(_ tracks: MovieTracks) -> Int? {
        let subs = tracks.subtitles
        switch subtitles {
        case .none:
            return nil
        case .forced:
            let forced = subs.filter(\.looksForced)
            return (forced.first { Languages.name($0.language) == "Español" } ?? forced.first)?.id
        case .spa, .eng:
            let want = Languages.name(subtitles.rawValue)
            return subs.first { Languages.name($0.language) == want && !$0.looksForced }?.id
                ?? subs.first { Languages.name($0.language) == want }?.id
        }
    }
}
