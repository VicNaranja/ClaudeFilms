import SwiftUI

struct CarouselView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let movies = model.carouselMovies
        let index = min(max(model.carouselIndex, 0), max(movies.count - 1, 0))
        let current = movies.isEmpty ? nil : movies[index]
        let _ = KeyLog.write("[body] carrusel idx=\(index)")

        GeometryReader { geo in
            // Carátulas lo más grandes posible: todo el alto libre (descontando barras y título),
            // sin pasar de 2/3 del alto ni de un ancho razonable.
            let posterH = max(220, min(geo.size.height - 345, geo.size.height * 0.66, geo.size.width * 0.6, 820))
            let posterW = posterH * 2 / 3

            ZStack {
                BackdropBackground(movie: current, blur: 45, dim: 0.30)
                    .animation(.easeInOut(duration: 0.5), value: current?.id)

                VStack(spacing: 0) {
                    topBar(count: movies.count, index: index)
                        .padding(.horizontal, 36)
                        .padding(.top, 30)

                    Spacer(minLength: 8)

                    if movies.isEmpty {
                        Text("No hay películas en este género")
                            .font(.title2).foregroundStyle(.white.opacity(0.6))
                    } else {
                        ZStack {
                            ForEach(visible(index, movies.count), id: \.self) { i in
                                CarouselItem(movie: movies[i], offset: i - index, width: posterW, height: posterH)
                                    .onTapGesture {
                                        if i == index { model.openDetail() } else { model.selectCarousel(i) }
                                    }
                            }
                        }
                        .frame(width: geo.size.width, height: posterH * 1.12, alignment: .top)
                        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: index)

                        // Alto fijo: así el carrusel no sube ni baja según la peli tenga géneros o no.
                        ZStack(alignment: .top) {
                            if let current {
                                infoBlock(current)
                                    .id(current.id)
                                    .transition(.opacity)
                            }
                        }
                        .frame(height: 112, alignment: .top)
                        .animation(.easeInOut(duration: 0.25), value: current?.id)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 22) {
                        KeyHint(keys: ["←", "→"], text: "Pasar carátulas (o desliza con dos dedos)")
                        KeyHint(keys: ["Enter"], text: "Ver ficha")
                        KeyHint(keys: ["A–Z"], text: "Saltar a letra")
                        KeyHint(keys: ["Esc", "borrar"], text: "Géneros")
                    }
                    .padding(.bottom, 18)
                }
            }
        }
    }

    private func visible(_ index: Int, _ count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return Array(max(0, index - 7)...min(count - 1, index + 7))
    }

    private func topBar(count: Int, index: Int) -> some View {
        HStack {
            GlassButton(icon: "chevron.left", label: "Géneros") { model.goBack() }
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: Theme.icon(for: model.filter))
                    .foregroundStyle(Theme.accent)
                Text(model.title(for: model.filter))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
            }
            .shadow(color: .black.opacity(0.5), radius: 6)
            Spacer()
            Text(count == 0 ? "" : "\(index + 1) / \(count)")
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(.white.opacity(0.08)))
        }
    }

    private func infoBlock(_ movie: Movie) -> some View {
        VStack(spacing: 8) {
            Text(movie.displayTitle)
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.7), radius: 8)
            HStack(spacing: 14) {
                if let y = movie.displayYear { Text(String(y)) }
                if let r = movie.runtimeText { Text(r) }
                if let rating = movie.info?.rating, rating > 0 {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                        .foregroundStyle(Theme.accent)
                }
                if movie.isDVD { Text("DVD").font(.system(size: 11, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.6))) }
                if let edition = movie.edition { EditionBadge(edition: edition) }
                // La marca de estado (identificada / elegida por ti / por revisar) solo se ve en la ficha.
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.8))
            if let genres = movie.info?.genres, !genres.isEmpty {
                Text(genres.joined(separator: " · "))
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 60)
    }
}

/// Una carátula del carrusel, colocada en 3D según su distancia a la seleccionada.
struct CarouselItem: View {
    let movie: Movie
    let offset: Int
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let distance = CGFloat(abs(offset))
        let side: CGFloat = offset < 0 ? -1 : 1
        let x: CGFloat = offset == 0 ? 0 : side * (width * 0.80 + (distance - 1) * width * 0.34)
        let angle: Double = offset == 0 ? 0 : (offset < 0 ? 50 : -50)
        let isCenter = offset == 0

        VStack(spacing: 3) {
            PosterImage(movie: movie, cornerRadius: 10)
                .frame(width: width, height: height)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isCenter ? Theme.accent.opacity(0.9) : .white.opacity(0.08), lineWidth: isCenter ? 2 : 1)
                )
            // Reflejo
            PosterImage(movie: movie, cornerRadius: 10)
                .frame(width: width, height: height)
                .scaleEffect(x: 1, y: -1)
                .frame(width: width, height: height * 0.22, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom))
        }
        // Sombra grande solo en la carátula central; en las laterales, una ligera (cuestan mucho en 4K).
        .shadow(color: isCenter ? Theme.accent.opacity(0.25) : .black.opacity(0.45), radius: isCenter ? 26 : 6, y: isCenter ? 10 : 4)
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .scaleEffect(isCenter ? 1.0 : 0.86)
        .brightness(isCenter ? 0 : -0.16 - min(distance, 5) * 0.035)
        .offset(x: x)
        .zIndex(-Double(distance))
        .opacity(distance > 6 ? 0 : 1)
        .contentShape(Rectangle())
    }
}
