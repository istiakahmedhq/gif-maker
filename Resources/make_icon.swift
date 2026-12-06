import AppKit
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: size - inset*2, height: size - inset*2)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowBlurRadius = 30; shadow.shadowOffset = NSSize(width: 0, height: -12); shadow.shadowColor = NSColor.black.withAlphaComponent(0.3); shadow.set()
NSGradient(colors: [NSColor(red: 0.98, green: 0.42, blue: 0.30, alpha: 1), NSColor(red: 0.55, green: 0.24, blue: 0.85, alpha: 1)])!.draw(in: path, angle: -60)
NSGraphicsContext.current?.restoreGraphicsState()
// film strip holes
NSColor.white.withAlphaComponent(0.22).setFill()
for i in 0..<6 {
  let x = rect.minX + 60 + CGFloat(i) * ((rect.width - 160) / 5)
  NSBezierPath(roundedRect: NSRect(x: x, y: rect.maxY - 95, width: 44, height: 44), xRadius: 10, yRadius: 10).fill()
  NSBezierPath(roundedRect: NSRect(x: x, y: rect.minY + 51, width: 44, height: 44), xRadius: 10, yRadius: 10).fill()
}
let para = NSMutableParagraphStyle(); para.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 300, weight: .heavy), .foregroundColor: NSColor.white, .paragraphStyle: para, .kern: 6]
let s = NSAttributedString(string: "GIF", attributes: attrs)
let h = s.size().height
s.draw(in: NSRect(x: rect.minX, y: rect.midY - h/2 - 10, width: rect.width, height: h))
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
