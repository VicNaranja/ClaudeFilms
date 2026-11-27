import AppKit
import SwiftUI

/// Pantalla completa propia de ClaudeFilms.
///
/// La pantalla completa de macOS mete la app en un escritorio aparte, y al cerrar VLC macOS te
/// deja en el escritorio 1 sin permitir que ClaudeFilms vuelva sola. Esta, en cambio, hace que la
/// ventana ocupe toda la pantalla y oculta la barra de menús y el Dock, pero sin cambiar de
/// escritorio: al cerrar VLC, ClaudeFilms ya está ahí debajo.
@MainActor
final class WindowManager {
    static let shared = WindowManager()
    private static let defaultsKey = "kioskFullScreen"

    private(set) weak var window: NSWindow?
    private(set) var isFullScreen = false
    private var savedFrame: NSRect?
    var onChange: ((Bool) -> Void)?

    /// Se llama cuando la ventana principal está lista.
    func attach(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        // Sin pantalla completa de macOS: el botón verde solo maximiza.
        w.collectionBehavior.remove(.fullScreenPrimary)
        w.collectionBehavior.insert(.fullScreenNone)
        // Ventana opaca: el Mac no tiene que mezclarla con lo que hay detrás (más fluida en 4K).
        w.isOpaque = true
        w.backgroundColor = NSColor(red: 0.035, green: 0.035, blue: 0.055, alpha: 1)
        // La app siempre arranca en ventana normal (la barra solo se oculta cuando tú lo pides).
        UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        NSApp.presentationOptions = []
        // Si macOS recuerda el tamaño de cuando estaba a pantalla completa, vuelve a uno de ventana.
        if let screen = w.screen ?? NSScreen.main,
           w.frame.width >= screen.frame.width - 1, w.frame.height >= screen.visibleFrame.height {
            w.setFrame(defaultFrame(on: screen), display: true)
        }
    }

    private func defaultFrame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        let size = NSSize(width: min(1600, visible.width * 0.8), height: min(1000, visible.height * 0.8))
        return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// Doble clic en la franja superior (la barra de título): entra o sale de pantalla completa.
    /// Devuelve true si el clic era para eso (y así macOS no hace su «zoom» de siempre).
    func handleDoubleClick(_ e: NSEvent) -> Bool {
        guard e.clickCount == 2, let w = e.window, w === window else { return false }
        let distanceFromTop = w.frame.height - e.locationInWindow.y
        guard distanceFromTop <= 30 else { return false }
        toggle()
        return true
    }

    func toggle() { isFullScreen ? exit() : enter() }

    private func fullScreenFrame(_ screen: NSScreen) -> NSRect { screen.frame }

    /// Ventana negra sin bordes detrás de la app en pantalla completa: por las esquinas
    /// redondeadas de la ventana (macOS no deja quitarlas ni que la ventana sobresalga de la
    /// pantalla) ya no asoma el escritorio, sino negro.
    private var backdrop: NSWindow?

    private func showBackdrop(on screen: NSScreen, behind w: NSWindow) {
        let b = backdrop ?? {
            let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            win.backgroundColor = .black
            win.isOpaque = true
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.isReleasedWhenClosed = false
            win.collectionBehavior = [.fullScreenNone, .ignoresCycle]
            return win
        }()
        backdrop = b
        b.setFrame(screen.frame, display: false)
        b.order(.below, relativeTo: w.windowNumber)
    }

    func enter(animated: Bool = true) {
        guard !isFullScreen, let w = window, let screen = w.screen ?? NSScreen.main else { return }
        savedFrame = w.frame
        isFullScreen = true
        setTrafficLightsHidden(true)
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]   // aparecen al acercar el ratón
        onChange?(true)
        showBackdrop(on: screen, behind: w)
        w.hasShadow = false          // sin sombra no se dibuja la línea gris del borde redondeado
        w.setFrame(fullScreenFrame(screen), display: true, animate: animated)
    }

    func exit(animated: Bool = true) {
        guard isFullScreen, let w = window else { return }
        isFullScreen = false
        NSApp.presentationOptions = []
        backdrop?.orderOut(nil)
        w.hasShadow = true
        setTrafficLightsHidden(false)
        let fallback = (w.screen ?? NSScreen.main).map(defaultFrame) ?? w.frame
        w.setFrame(savedFrame ?? fallback, display: true, animate: animated)
        onChange?(false)
    }

    /// Si cambia la resolución o el monitor, la ventana vuelve a ocupar toda la pantalla.
    func refitIfNeeded() {
        guard isFullScreen, let w = window, let screen = w.screen ?? NSScreen.main else { return }
        if w.frame != fullScreenFrame(screen) { w.setFrame(fullScreenFrame(screen), display: true) }
        showBackdrop(on: screen, behind: w)
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
    }

    private func setTrafficLightsHidden(_ hidden: Bool) {
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(b)?.isHidden = hidden
        }
    }
}

/// Da acceso a la NSWindow de SwiftUI.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let w = view.window { onWindow(w) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let w = nsView.window { DispatchQueue.main.async { onWindow(w) } }
    }
}
