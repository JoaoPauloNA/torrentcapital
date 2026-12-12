import AppKit
let size = NSSize(width: 680, height: 430)
let image = NSImage(size: size)
image.lockFocus()
NSColor(red: 0.96, green: 0.98, blue: 0.98, alpha: 1).setFill()
NSRect(origin: .zero, size: size).fill()
func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ font: NSFont, _ color: NSColor) {
    (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
}
let teal = NSColor(red: 0.05, green: 0.43, blue: 0.41, alpha: 1)
text("TorrentCapital", 44, 351, .systemFont(ofSize: 31, weight: .semibold), teal)
text("Seus downloads, sob seu controle.", 46, 321, .systemFont(ofSize: 15), .secondaryLabelColor)
text("→", 307, 183, .systemFont(ofSize: 48, weight: .ultraLight), teal)
text("Arraste o TorrentCapital para Aplicativos.", 170, 64, .systemFont(ofSize: 16, weight: .medium), teal)
text("Depois, ejete este disco e abra o app em Aplicativos.", 155, 36, .systemFont(ofSize: 12), .secondaryLabelColor)
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
