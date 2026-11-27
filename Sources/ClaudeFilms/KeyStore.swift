import Foundation

/// Guarda la clave de TMDB en un archivo privado (permisos 600: solo tu usuario puede leerlo)
/// dentro de ~/Library/Application Support/ClaudeFilms.
///
/// No se usa el llavero del Mac porque la app se firma de forma local y, cada vez que se
/// recompila, macOS la trata como una app nueva y pediría la contraseña para leer la clave.
enum KeyStore {
    private static let url = AppPaths.support.appendingPathComponent("tmdb.key")

    static func save(_ value: String) {
        let fm = FileManager.default
        try? Data(value.utf8).write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func load() -> String? {
        guard let data = try? Data(contentsOf: url),
              let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { return nil }
        return s
    }

    static func exists() -> Bool { load() != nil }

    static func delete() { try? FileManager.default.removeItem(at: url) }
}
