import Foundation

/// Recorre la carpeta raíz y devuelve una película por cada archivo de vídeo o carpeta de DVD.
enum LibraryScanner {
    static let videoExtensions: Set<String> = [
        "mkv", "avi", "mp4", "m4v", "mov", "wmv", "mpg", "mpeg", "m2ts", "ts", "divx", "webm", "iso"
    ]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    /// Carpetas que no contienen películas (cortos, extras…): se ignoran por completo.
    static let skippedFolders: Set<String> = [
        "cortos", "corto", "extras", "extra", "bonus", "featurettes", "trailers", "trailer", "samples", "sample",
    ]

    static func scan(root: URL) throws -> [Movie] {
        let fm = FileManager.default
        let rootPath = root.standardizedFileURL.path
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rootPath, isDirectory: &isDir), isDir.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }

        guard let en = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var found: [(url: URL, isDVD: Bool)] = []
        for case let url as URL in en {
            let name = url.lastPathComponent
            if name.hasPrefix("._") { continue }
            let dir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if dir {
                let low = name.lowercased()
                if low == "@eadir" || low == "#recycle" || low == "#snapshot" || skippedFolders.contains(low) {
                    en.skipDescendants()
                } else if name.uppercased() == "VIDEO_TS" {
                    found.append((url, true))
                    en.skipDescendants()
                }
                continue
            }
            let ext = url.pathExtension.lowercased()
            if name.uppercased() == "VIDEO_TS.IFO",
               url.deletingLastPathComponent().lastPathComponent.uppercased() != "VIDEO_TS" {
                // DVD con los archivos sueltos, sin subcarpeta VIDEO_TS
                found.append((url.deletingLastPathComponent(), true))
                continue
            }
            guard videoExtensions.contains(ext) else { continue }
            if name.lowercased().contains("sample") { continue }
            found.append((url, false))
        }

        var movies: [Movie] = []
        for item in found {
            let path = item.url.standardizedFileURL.path
            guard path.hasPrefix(rootPath) else { continue }
            var rel = String(path.dropFirst(rootPath.count))
            while rel.hasPrefix("/") { rel.removeFirst() }

            let queries = TitleParser.queries(relativePath: rel, isDVD: item.isDVD)
            let guess = queries.first ?? (title: item.url.deletingPathExtension().lastPathComponent, year: nil)
            let cover = findCover(for: item.url, isDVD: item.isDVD, rootPath: rootPath)

            movies.append(Movie(
                relativePath: rel,
                folderGenre: TitleParser.folderGenre(relativePath: rel),
                guessedTitle: guess.title,
                guessedYear: guess.year,
                isDVD: item.isDVD,
                localCoverFile: cover.flatMap(cacheCover),
                info: nil,
                manualMatch: false,
                lookupFailed: false,
                addedDate: Date()
            ))
        }
        return movies.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    /// Busca un jpg/png en la carpeta de la peli y en las superiores (sin llegar al género ni a la raíz).
    private static func findCover(for url: URL, isDVD: Bool, rootPath: String) -> URL? {
        let fm = FileManager.default
        var dir = url.deletingLastPathComponent()
        if isDVD && url.lastPathComponent.uppercased() != "VIDEO_TS" { dir = url }
        for _ in 0..<3 {
            let path = dir.standardizedFileURL.path
            guard path.count > rootPath.count, path.hasPrefix(rootPath) else { break }
            let rel = path.dropFirst(rootPath.count).split(separator: "/")
            if rel.count < 1 { break }
            if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
                let images = files.filter { imageExtensions.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix("._") }
                let best = images.max { a, b in
                    let sa = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let sb = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    return sa < sb
                }
                if let best { return best }
            }
            if rel.count <= 1 { break }   // ya estamos en la carpeta de género
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    /// Copia la carátula a la caché local para que la app funcione aunque el NAS esté apagado.
    private static func cacheCover(_ url: URL) -> String? {
        let name = "local-\(stableHash(url.path)).\(url.pathExtension.lowercased())"
        let dest = AppPaths.images.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: dest.path) {
            do { try FileManager.default.copyItem(at: url, to: dest) } catch { return nil }
        }
        return name
    }
}
