import AppKit
import Foundation

func fail(_ message: String) -> Never {
    fputs("ERROR: \(message)\n", stderr)
    exit(1)
}
let args = CommandLine.arguments
if args.count != 3 { fail("Expected ICNS and decoded iconset paths") }
let iconURL = URL(fileURLWithPath: args[1])
guard let icon = NSImage(contentsOf: iconURL), icon.isValid else { fail("Native ICNS cannot be loaded") }
let decoded = URL(fileURLWithPath: args[2], isDirectory: true)
var checked = 0
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        let pixels = size * scale
        guard let png = try? Data(contentsOf: decoded.appendingPathComponent(name)),
              let bitmap = NSBitmapImageRep(data: png),
              bitmap.pixelsWide == pixels, bitmap.pixelsHigh == pixels, bitmap.hasAlpha else { fail("Missing or invalid native icon representation: \(name)") }
        for x in [0, pixels - 1] { for y in [0, pixels - 1] {
            guard let color = bitmap.colorAt(x: x, y: y), color.alphaComponent < 0.001 else { fail("Opaque corner in \(name)") }
        }}
        guard let center = bitmap.colorAt(x: pixels / 2, y: pixels / 2), center.alphaComponent > 0.95 else { fail("Missing opaque artwork in \(name)") }
        checked += 1
    }
}
print("Native iconutil round trip: \(checked) representations, correct sizes and transparent corners.")
