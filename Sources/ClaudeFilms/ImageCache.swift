import AppKit
import CoreImage

final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, NSImage>()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init() { cache.countLimit = 500 }

    func image(at path: String) -> NSImage? {
        if let img = cache.object(forKey: path as NSString) { return img }
        guard let img = timed("leer imagen \((path as NSString).lastPathComponent)", { NSImage(contentsOfFile: path) }) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }

    /// Versión pequeña y ya difuminada de una imagen, para los fondos.
    ///
    /// Difuminar en SwiftUI una imagen del tamaño de la ventana (en 4K, 3840×2160) en cada fotograma
    /// es muy costoso. Como el fondo va borroso igualmente, se difumina una sola vez a 360 px de
    /// ancho y luego se amplía: se ve igual y cuesta una fracción.
    func blurred(at path: String, radius: CGFloat) -> NSImage? {
        let key = "\(path)#blur\(Int(radius))" as NSString
        if let img = cache.object(forKey: key) { return img }
        guard let source = image(at: path),
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }

        let input = CIImage(cgImage: cg)
        let targetWidth: CGFloat = 360
        let scale = targetWidth / max(input.extent.width, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let sigma = max(2, radius * targetWidth / 1600)
        let output = small.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(sigma))
            .cropped(to: small.extent)
        guard let result = timed("difuminar \((path as NSString).lastPathComponent)", { ciContext.createCGImage(output, from: small.extent) }) else { return nil }
        let img = NSImage(cgImage: result, size: NSSize(width: small.extent.width, height: small.extent.height))
        cache.setObject(img, forKey: key)
        return img
    }
}
