import Foundation

/// Vigilante del hilo principal, solo para diagnóstico (funciona únicamente si existe teclas.log).
///
/// Cada 50 ms pregunta al hilo principal «¿sigues ahí?». Si tarda más de 0,25 s en contestar,
/// lo apunta en el registro; y si pasa de 0,4 s, saca con `sample` una foto de qué estaba haciendo
/// (como mucho unas pocas por sesión), para saber qué bloquea la pantalla.
enum MainThreadWatchdog {
    private static let queue = DispatchQueue(label: "claudefilms.vigilante")
    private static var timer: DispatchSourceTimer?
    private static var sentAt: UInt64?          // cuándo se envió la pregunta aún sin respuesta
    private static var sampledThisStall = false
    private static var samplesTaken = 0
    private static let maxSamples = 6

    static func start() {
        guard FileManager.default.fileExists(atPath: KeyLog.url.path) else { return }
        queue.async {
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 2, repeating: .milliseconds(50))
            t.setEventHandler { tick() }
            t.resume()
            timer = t
        }
        KeyLog.write("[vigilante] activo")
    }

    private static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

    private static func tick() {
        if let sent = sentAt {
            // Sigue sin contestar: si ya va para largo, foto de lo que hace.
            let waited = Double(now() - sent) / 1e6
            if waited > 400, !sampledThisStall, samplesTaken < maxSamples {
                sampledThisStall = true
                samplesTaken += 1
                takeSample(number: samplesTaken)
            }
            return
        }
        let sent = now()
        sentAt = sent
        DispatchQueue.main.async {
            let answered = now()
            queue.async {
                let latency = Double(answered - sent) / 1e6
                if latency > 250 {
                    KeyLog.write(String(format: "[bloqueo] el hilo principal estuvo ocupado %.0f ms", latency))
                }
                sentAt = nil
                sampledThisStall = false
            }
        }
    }

    private static func takeSample(number: Int) {
        let stamp = Int(Date().timeIntervalSince1970)
        let file = AppPaths.support.appendingPathComponent("muestra-\(stamp)-\(number).txt")
        KeyLog.write("[bloqueo] hilo principal ocupado > 400 ms: guardando muestra \(file.lastPathComponent)")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "1", "-mayDie", "-file", file.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

/// Mide lo que tarda algo y lo apunta si pasa del umbral (solo con el registro activo).
@inline(__always)
func timed<T>(_ label: @autoclosure () -> String, over thresholdMs: Double = 30, _ work: () -> T) -> T {
    let start = DispatchTime.now().uptimeNanoseconds
    let result = work()
    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    if ms > thresholdMs { KeyLog.write(String(format: "[lento] %@: %.0f ms", label(), ms)) }
    return result
}
