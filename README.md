# ClaudeFilms

Videoclub para Mac: recorre una carpeta de películas (por ejemplo, en el NAS), las muestra en un
carrusel de carátulas y las reproduce en VLC.

![ClaudeFilms: géneros, carrusel, búsqueda y ficha con audio y subtítulos](docs/demo.gif)

## Compilar

```bash
./build.sh
```

Genera `ClaudeFilms.app` en esta carpeta. Usa `swiftc` directamente (no hace falta Xcode).
El script incluye un apaño para Command Line Tools con archivos de dos versiones mezclados.

## Qué hace (versión 1.0)

- **Biblioteca**: una película por archivo de vídeo o carpeta de DVD; «Actualizar carpetas» añade
  las nuevas y quita las borradas. Base de datos en XML en
  `~/Library/Application Support/ClaudeFilms/biblioteca.xml`.
- **TMDB**: identificación manual (ficha → Identificar / Revisar pendientes) o automática solo de las
  seguras (Ajustes). Títulos propios, carátula propia o de TMDB por película.
- **Pantallas**: géneros (TMDB o tus carpetas) con buscador, carrusel 3D y ficha con audio/subtítulos.
- **Teclado**: ← → ↑ ↓, Enter, Esc/⌫, A/S (audio/subtítulos), C (carátula), ⌘F (buscar),
  ⌃⌘F o doble clic arriba (pantalla completa propia). Trackpad: deslizar con dos dedos.
- **Reproducción**: VLC a pantalla completa con la pista de audio y subtítulos elegidos.

## Modos de prueba por terminal

```bash
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --scan-test /Volumes/Pelis   # títulos que deduce
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --lookup-test                # simula TMDB sin guardar
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --search "título" [año]      # busca en TMDB
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --find "texto"               # buscador de la app
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --tracks archivo.mkv         # pistas de audio/subtítulos
ClaudeFilms.app/Contents/MacOS/ClaudeFilms --render carousel 1920 1080 salida.png [peli]
```

Datos e imágenes de The Movie Database (TMDB). Esta app usa la API de TMDB pero no está avalada ni
certificada por TMDB.
