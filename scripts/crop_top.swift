// Recorta la parte de arriba de una imagen: swift crop_top.swift entrada.jpg salida.jpg ALTO
import AppKit

let args = CommandLine.arguments
guard args.count == 4, let height = Int(args[3]),
      let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("Uso: crop_top entrada salida alto"); exit(1)
}
// CGImage tiene el origen arriba a la izquierda: (0,0) es la esquina superior.
guard let cropped = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: min(height, cg.height))) else { exit(1) }
let rep = NSBitmapImageRep(cgImage: cropped)
let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
try! data.write(to: URL(fileURLWithPath: args[2]))
print("Recortada a \(cropped.width)×\(cropped.height)")
