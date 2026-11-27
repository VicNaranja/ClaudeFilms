import AppKit

/// Abre la película en VLC a pantalla completa (QuickTime no reproduce MKV ni DVD).
///
/// Pantalla completa: si ClaudeFilms está a pantalla completa vive en su propio escritorio, y al
/// cerrar VLC macOS te deja en el escritorio 1 sin permitir que ClaudeFilms se active sola. Por eso,
/// antes de abrir VLC, ClaudeFilms sale de pantalla completa (vuelve al escritorio 1) y, al regresar,
/// se vuelve a poner a pantalla completa.
enum Player {
    static let vlcBundleID = "org.videolan.vlc"
    private static var terminationObserver: NSObjectProtocol?
    private static var exitObserver: NSObjectProtocol?
    /// ClaudeFilms estaba a pantalla completa al reproducir: hay que restaurarla al volver.
    private(set) static var restoreFullScreen = false

    static var vlcURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: vlcBundleID)
    }

    static var mainWindow: NSWindow? { NSApp.windows.first(where: { $0.canBecomeMain }) }

    /// `extraArgs`: opciones de VLC para elegir audio y subtítulos (p. ej. --audio-track=1 --sub-track=0).
    /// `onFinished`: se llama cuando VLC se cierra.
    static func play(_ url: URL, isDVD: Bool, extraArgs: [String] = [],
                     onError: @escaping (String) -> Void, onFinished: @escaping () -> Void = {}) {
        var target = url.path
        if isDVD {
            // VLC reconoce como DVD la carpeta que contiene VIDEO_TS.
            target = url.lastPathComponent.uppercased() == "VIDEO_TS" ? url.deletingLastPathComponent().path : url.path
        }

        guard let vlc = vlcURL else {
            if !NSWorkspace.shared.open(url) {
                onError("No encuentro VLC. Instálalo desde videolan.org para reproducir MKV y DVD.")
            }
            return
        }

        log("reproducir: \(url.lastPathComponent) · ventana: \(windowState())")
        let launch = { launchVLC(vlc, target: target, extraArgs: extraArgs, onError: onError, onFinished: onFinished) }

        // ¿ClaudeFilms a pantalla completa? Primero sale (vuelve al escritorio 1) y después abre VLC.
        if let w = mainWindow, w.styleMask.contains(.fullScreen) {
            restoreFullScreen = true
            log("salgo de pantalla completa antes de abrir VLC")
            var launched = false
            let go = {
                guard !launched else { return }
                launched = true
                if let obs = exitObserver { NotificationCenter.default.removeObserver(obs); exitObserver = nil }
                launch()
            }
            exitObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main
            ) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { go() } }
            w.toggleFullScreen(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { go() }   // por si no llega el aviso
        } else {
            launch()
        }
    }

    private static func launchVLC(_ vlc: URL, target: String, extraArgs: [String],
                                  onError: @escaping (String) -> Void, onFinished: @escaping () -> Void) {
        // Desde macOS 14 una app no puede quitarle el primer plano a otra si esta no se lo cede.
        NSApp.yieldActivation(toApplicationWithBundleIdentifier: vlcBundleID)

        let config = NSWorkspace.OpenConfiguration()
        // --macosx-nativefullscreenmode: pantalla completa nativa de macOS (un espacio propio sin barra
        // de menús ni Dock). La de VLC solo los oculta si VLC ya era la app activa al empezar.
        config.arguments = ["--fullscreen", "--macosx-nativefullscreenmode", "--play-and-exit", "--no-video-title-show"]
            + extraArgs + [target]
        config.createsNewApplicationInstance = true
        config.activates = true
        NSWorkspace.shared.openApplication(at: vlc, configuration: config) { app, error in
            DispatchQueue.main.async {
                if let error {
                    log("error al abrir VLC: \(error.localizedDescription)")
                    restoreFullScreenIfNeeded()
                    onError("No se pudo abrir VLC: \(error.localizedDescription)")
                    return
                }
                guard let app else { return }
                log("VLC abierto (pid \(app.processIdentifier)) · ventana: \(windowState())")
                app.activate(from: NSRunningApplication.current, options: [])
                // VLC tarda un momento en crear su ventana: se le vuelve a dar el foco cuando ya la tiene.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    app.activate(from: NSRunningApplication.current, options: [])
                }
                returnWhenFinished(app, onFinished: onFinished)
            }
        }
    }

    /// Cuando VLC se cierra (al acabar la peli o al salir), ClaudeFilms vuelve al frente.
    private static func returnWhenFinished(_ app: NSRunningApplication, onFinished: @escaping () -> Void) {
        if let old = terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(old) }
        let pid = app.processIdentifier
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { note in
            guard let ended = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  ended.processIdentifier == pid else { return }
            if let obs = terminationObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(obs)
                terminationObserver = nil
            }
            log("VLC cerrado · ventana: \(windowState())")
            bringBack()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                bringBack()
                log("tras volver · ventana: \(windowState())")
                onFinished()
            }
        }
    }

    private static func bringBack() {
        NSApp.unhide(nil)
        NSApp.activate()
        if let window = mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        // Respaldo: pedirle a macOS que «abra» ClaudeFilms (la trae al frente si ya está abierta).
        if !NSApp.isActive {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in }
        }
    }

    /// Si ClaudeFilms estaba a pantalla completa al reproducir, vuelve a ponerse a pantalla completa.
    static func restoreFullScreenIfNeeded() {
        guard restoreFullScreen else { return }
        restoreFullScreen = false
        guard let w = mainWindow, !w.styleMask.contains(.fullScreen) else { return }
        log("vuelvo a pantalla completa · ventana: \(windowState())")
        w.makeKeyAndOrderFront(nil)
        w.toggleFullScreen(nil)
    }

    // MARK: - Diagnóstico (solo escribe si existe teclas.log en la carpeta de datos)

    private static func windowState() -> String {
        guard let w = mainWindow else { return "sin ventana" }
        let fullscreen = w.styleMask.contains(.fullScreen)
        return "activa=\(NSApp.isActive) visible=\(w.isVisible) enEspacioActual=\(w.isOnActiveSpace) pantallaCompleta=\(fullscreen) clave=\(w.isKeyWindow)"
    }

    private static func log(_ s: String) { KeyLog.write("[VLC] " + s) }
}
