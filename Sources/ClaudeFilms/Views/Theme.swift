import SwiftUI

enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.055)
    static let accent = Color(red: 1.0, green: 0.71, blue: 0.24)        // ámbar "neón de videoclub"
    static let accent2 = Color(red: 0.98, green: 0.30, blue: 0.42)      // rosa neón
    static let card = Color.white.opacity(0.06)

    static let gradients: [[Color]] = [
        [Color(red: 0.55, green: 0.15, blue: 0.20), Color(red: 0.20, green: 0.05, blue: 0.12)],
        [Color(red: 0.15, green: 0.30, blue: 0.60), Color(red: 0.05, green: 0.08, blue: 0.22)],
        [Color(red: 0.45, green: 0.22, blue: 0.62), Color(red: 0.12, green: 0.06, blue: 0.24)],
        [Color(red: 0.10, green: 0.45, blue: 0.42), Color(red: 0.03, green: 0.14, blue: 0.16)],
        [Color(red: 0.62, green: 0.38, blue: 0.10), Color(red: 0.22, green: 0.11, blue: 0.04)],
        [Color(red: 0.25, green: 0.48, blue: 0.20), Color(red: 0.06, green: 0.16, blue: 0.07)],
        [Color(red: 0.60, green: 0.16, blue: 0.45), Color(red: 0.20, green: 0.05, blue: 0.16)],
        [Color(red: 0.30, green: 0.32, blue: 0.40), Color(red: 0.09, green: 0.10, blue: 0.14)],
    ]

    static func gradient(for name: String) -> LinearGradient {
        let idx = Int(UInt64(stableHash(name), radix: 16)! % UInt64(gradients.count))
        return LinearGradient(colors: gradients[idx], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func icon(for filter: GenreFilter) -> String {
        let name: String
        switch filter {
        case .all: return "square.grid.3x3.fill"
        case .unidentified: return "questionmark.folder.fill"
        case .search: return "magnifyingglass"
        case .genre(let g): name = g
        case .folder(let f): name = f
        }
        // Se busca por palabra clave para que valga tanto para TMDB como para tus carpetas.
        let n = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        let table: [(String, String)] = [
            ("ciencia", "atom"), ("accion", "flame.fill"), ("aventura", "map.fill"),
            ("animacion", "sparkles"), ("infantil", "sparkles"), ("comedia", "theatermasks.fill"),
            ("crimen", "magnifyingglass"), ("documental", "video.fill"), ("amor", "heart.fill"),
            ("romance", "heart.fill"), ("drama", "cloud.rain.fill"), ("familia", "figure.2.and.child.holdinghands"),
            ("fantasia", "wand.and.stars"), ("historia", "building.columns.fill"), ("terror", "eye.fill"),
            ("thriller", "eye.fill"), ("musica", "music.note"), ("misterio", "questionmark.circle.fill"),
            ("pelicula de tv", "tv.fill"), ("suspense", "bolt.fill"), ("belica", "shield.fill"),
            ("western", "sun.dust.fill"),
        ]
        return table.first { n.contains($0.0) }?.1 ?? "film.fill"
    }
}

/// Carátula de una película (TMDB o jpg local) con un sustituto elegante si no hay imagen.
struct PosterImage: View {
    let movie: Movie
    var cornerRadius: CGFloat = 10

    var body: some View {
        // El rectángulo fija el tamaño (el del marco que le den); la imagen se recorta a él,
        // así todas las carátulas miden exactamente lo mismo aunque el jpg tenga otra proporción.
        Rectangle()
            .fill(Theme.gradient(for: movie.displayTitle))
            .overlay {
                if let path = movie.posterPath, let img = ImageCache.shared.image(at: path) {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "film")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(movie.displayTitle)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 12)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Fondo difuminado con la imagen de la película seleccionada.
struct BackdropBackground: View {
    let movie: Movie?
    var blur: CGFloat = 40
    var dim: Double = 0.55

    var body: some View {
        // El color de fondo ocupa exactamente la ventana; la imagen va encima como "overlay",
        // que no influye en el tamaño. Así el fondo nunca empuja ni descentra el contenido.
        Theme.background
            .overlay {
                // Imagen ya difuminada en pequeño (ver ImageCache.blurred): mucho más ligera que .blur().
                if let movie, let path = movie.backdropPath, let img = ImageCache.shared.blurred(at: path, radius: blur) {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.medium)
                        .scaledToFill()
                        .scaleEffect(1.15)
                        .opacity(0.9)
                        .id(path)
                        .transition(.opacity)
                }
            }
            .overlay {
                LinearGradient(
                    colors: [Theme.background.opacity(dim), Theme.background.opacity(min(dim + 0.3, 1)), Theme.background],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .clipped()
            .allowsHitTesting(false)
    }
}

/// Marca verde para las películas que tienen datos de TMDB (las demás no llevan marca).
struct StatusBadge: View {
    let movie: Movie
    var body: some View {
        if movie.info != nil {
            Label("Datos de TMDB", systemImage: "checkmark.seal.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.green.opacity(0.14)))
                .overlay(Capsule().stroke(Color.green.opacity(0.35)))
                .fixedSize()
        }
    }
}

/// Etiqueta con la versión de la película (cines, extendida, montaje del director…).
struct EditionBadge: View {
    let edition: String
    var body: some View {
        Label(edition, systemImage: "film.stack")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(red: 0.80, green: 0.62, blue: 1.0))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color(red: 0.55, green: 0.35, blue: 0.95).opacity(0.18)))
            .overlay(Capsule().stroke(Color(red: 0.70, green: 0.50, blue: 1.0).opacity(0.45)))
            .fixedSize()
    }
}

/// Fondo de la pantalla principal: una sala de cine (foto de Unsplash, uso libre), oscurecida
/// con un degradado para que las tarjetas de género se lean bien.
struct CinemaBackground: View {
    static let imageName = "fondo-cine-propio"
    static let image: NSImage? = {
        guard let url = Bundle.main.url(forResource: imageName, withExtension: "jpg", subdirectory: "Fondos") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Theme.background
            .overlay {
                if let img = Self.image {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
            }
            .overlay {
                // Más suave abajo para que se vean las butacas.
                LinearGradient(stops: [
                    .init(color: Theme.background.opacity(0.50), location: 0.0),
                    .init(color: Theme.background.opacity(0.25), location: 0.30),
                    .init(color: Theme.background.opacity(0.35), location: 0.65),
                    .init(color: Theme.background.opacity(0.60), location: 1.0),
                ], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .allowsHitTesting(false)
    }
}

/// Tecla dibujada para las ayudas de teclado.
struct KeyCap: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.25), lineWidth: 1))
    }
}

struct KeyHint: View {
    let keys: [String]
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            ForEach(keys, id: \.self) { KeyCap(label: $0) }
            Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// Logotipo con efecto neón.
struct Logo: View {
    var size: CGFloat = 34
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.rectangle.on.rectangle.fill")
                .font(.system(size: size * 0.8, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text("Claude")
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            + Text("Films")
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.accent)
        }
        .shadow(color: Theme.accent.opacity(0.45), radius: 14)
    }
}

/// Barra inferior con el progreso de la actualización.
struct StatusBar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let text = model.statusText {
            HStack(spacing: 12) {
                if model.busy {
                    if let p = model.progress {
                        ProgressView(value: p).frame(width: 160).tint(Theme.accent)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Capsule().fill(.black.opacity(0.55)))
            .overlay(Capsule().stroke(.white.opacity(0.12)))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
