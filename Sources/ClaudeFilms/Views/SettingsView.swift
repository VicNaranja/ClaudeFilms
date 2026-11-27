import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var keyStatus: String?
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Ajustes").font(.system(size: 24, weight: .heavy, design: .rounded))
                Spacer()
                Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            section("Carpeta de películas", icon: "folder.fill") {
                HStack {
                    Text(model.db?.rootPath ?? "Sin elegir")
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Cambiar…") {
                        if let url = model.pickFolder() {
                            model.setRoot(url)
                            model.refreshLibrary()
                        }
                    }
                }
                if let last = model.db?.lastScan {
                    Text("Último escaneo: \(last.formatted(date: .abbreviated, time: .shortened)) · \(model.allMovies.count) películas")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }

            section("Clave de TMDB", icon: "key.fill") {
                HStack(spacing: 6) {
                    Image(systemName: model.hasKey ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.hasKey ? .green : Theme.accent)
                    Text(model.hasKey ? "Hay una clave guardada." : "No hay ninguna clave guardada.")
                        .font(.system(size: 12))
                }
                HStack {
                    SecureField(model.hasKey ? "Pega una clave nueva para sustituirla" : "Clave de API o token de lectura", text: $key)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        Task {
                            checking = true
                            let ok = await model.saveKey(key)
                            checking = false
                            keyStatus = ok ? "✓ Clave válida y guardada." : "✗ Esa clave no funciona."
                            if ok { key = "" }
                        }
                    } label: {
                        if checking { ProgressView().controlSize(.small) } else { Text("Guardar") }
                    }
                    .disabled(key.isEmpty || checking)
                }
                HStack {
                    if let keyStatus { Text(keyStatus).font(.system(size: 12)) }
                    Spacer()
                    Link("Conseguir una clave en themoviedb.org", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                        .font(.system(size: 12))
                }
            }

            section("Géneros", icon: "square.grid.2x2.fill") {
                Picker("Usar los géneros de", selection: $model.genreSource) {
                    ForEach(GenreSource.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                Text("«TMDB» agrupa por los géneros oficiales (una peli puede estar en varios). «Mis carpetas» usa las carpetas de primer nivel de tu biblioteca (@ACCION, @COMEDIA…).")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("Títulos", icon: "textformat") {
                Picker("Mostrar el título de", selection: $model.titleSource) {
                    ForEach(TitleSource.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                Text("«TMDB» usa el título oficial en español; «Mis carpetas» usa el nombre de la carpeta de cada peli. Para cambiar el de una peli concreta, pulsa el lápiz junto al título en su ficha.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("Carátulas", icon: "photo.on.rectangle.angled") {
                Picker("Mostrar primero", selection: $model.coverSource) {
                    ForEach(CoverSource.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                Toggle("En las sagas (un mismo jpg para varias pelis), usar la carátula de TMDB de cada peli",
                       isOn: $model.tmdbCoversForSagas)
                    .disabled(model.coverSource == .tmdb)
                    .font(.system(size: 12))
                Text("Tus jpg del NAS nunca se modifican: la app solo los lee y guarda una copia. Las de TMDB se guardan aparte, así que puedes cambiar esta opción cuando quieras. Si una peli no tiene la carátula elegida, se usa la otra.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("Reproducción", icon: "play.rectangle.fill") {
                Picker("Reproductor", selection: $model.useEmbeddedPlayer) {
                    Text("Integrado en ClaudeFilms").tag(true)
                    Text("VLC (app aparte)").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 380)
                HStack(spacing: 24) {
                    Picker("Audio preferido", selection: $model.audioPref) {
                        ForEach(AudioPref.allCases) { Text($0.label).tag($0) }
                    }
                    .frame(width: 240)
                    Picker("Subtítulos", selection: $model.subtitlePref) {
                        ForEach(SubtitlePref.allCases) { Text($0.label).tag($0) }
                    }
                    .frame(width: 220)
                }
                Text("Se preseleccionan al abrir la ficha de cada peli; ahí puedes cambiarlos antes de reproducir (teclas A y S).")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("Biblioteca", icon: "film.stack.fill") {
                HStack(spacing: 10) {
                    Button("Actualizar carpetas") { model.refreshLibrary(); dismiss() }
                        .disabled(model.busy || model.db == nil)
                    Spacer()
                    Button("Ver base de datos (XML)") { model.revealDatabase() }
                }
                Text("«Actualizar» solo mira tus carpetas: añade las pelis nuevas y quita las que hayas borrado. No consulta TMDB.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("Identificar con TMDB (solo seguras)") { model.identifyWithTMDB(); dismiss() }
                        .disabled(model.busy || model.db == nil || !model.hasKey)
                    Button("Rehacer las automáticas") { model.identifyWithTMDB(redownloadAll: true); dismiss() }
                        .disabled(model.busy || model.db == nil || !model.hasKey)
                }
                .padding(.top, 4)
                Text("Busca en TMDB las pelis sin datos y solo asigna las que estén 100 % claras; las dudosas quedan «Por revisar». Nunca toca las que hayas elegido a mano ni los títulos que hayas puesto tú. Solo se ejecuta cuando pulsas el botón.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                Text("Datos e imágenes de The Movie Database (TMDB). Esta app usa la API de TMDB pero no está avalada ni certificada por TMDB.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(width: 620)
    }

    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
            content()
        }
    }
}
