import AppKit
import CoreGraphics

// Renders the LexiCPE app icon and every AppIcon.appiconset size from one vector definition.
// Geometry is in a 1024x1024 design space and mirrors Design/AppIcon.svg exactly.

let S: CGFloat = 1024
let designURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let repoRootURL = designURL.deletingLastPathComponent()
let outDir = repoRootURL
    .appendingPathComponent("LexiCPE/Assets.xcassets/AppIcon.appiconset")
    .path
let designDir = designURL.path

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: a)
}

let cBg    = rgb(0xDEF0E4)
let cBody  = rgb(0x0B7A45)
let cWave  = rgb(0x2CB272)
let cWhite = rgb(0xFFFFFF)

func bitmapContext(_ size: Int) -> CGContext? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    return CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                     bytesPerRow: 0, space: space,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

/// Arc bowed upward, parametrised by phi measured from straight up.
func signalArc(cx: CGFloat, cy: CGFloat, r: CGFloat, spanDeg: CGFloat, segments: Int = 260) -> CGPath {
    let p = CGMutablePath()
    let span = spanDeg * .pi / 180
    for i in 0...segments {
        let phi = -span + (2 * span) * CGFloat(i) / CGFloat(segments)
        let pt = CGPoint(x: cx + r * sin(phi), y: cy - r * cos(phi))
        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    return p
}

func drawIcon(_ ctx: CGContext, pixelSize: Int) {
    let k = CGFloat(pixelSize) / S
    ctx.saveGState()
    ctx.translateBy(x: 0, y: CGFloat(pixelSize))
    ctx.scaleBy(x: 1, y: -1)
    ctx.scaleBy(x: k, y: k)
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)

    // squircle background
    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: S, height: S),
                       cornerWidth: 240, cornerHeight: 240, transform: nil))
    ctx.setFillColor(cBg)
    ctx.fillPath()

    // device chassis: bold slab, ~48% of the canvas width
    ctx.addPath(CGPath(roundedRect: CGRect(x: 268, y: 636, width: 488, height: 160),
                       cornerWidth: 68, cornerHeight: 68, transform: nil))
    ctx.setFillColor(cBody)
    ctx.fillPath()

    // emitted signal fan, concentric arcs spanning the chassis width
    // 16px is optically hinted down to a single arc so it does not merge into a blob
    let radii: [CGFloat] = pixelSize <= 20 ? [320] : [178, 320]
    let stroke: CGFloat = pixelSize <= 20 ? 104 : 82
    ctx.setStrokeColor(cWave)
    ctx.setLineWidth(stroke)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    for r in radii {
        ctx.addPath(signalArc(cx: 512, cy: 636, r: r, spanDeg: 50))
        ctx.strokePath()
    }

    // family signature glint
    ctx.setFillColor(rgb(0xFFFFFF, 0.35))
    ctx.fillEllipse(in: CGRect(x: 790 - 62, y: 202 - 62, width: 124, height: 124))
    ctx.setFillColor(cWhite)
    ctx.fillEllipse(in: CGRect(x: 790 - 36, y: 202 - 36, width: 72, height: 72))

    ctx.restoreGState()
}

func renderIcon(pixelSize: Int) -> CGImage? {
    let ss = pixelSize <= 64 ? 8 : (pixelSize <= 256 ? 4 : 2)
    let big = pixelSize * ss
    guard let ctx = bitmapContext(big) else { return nil }
    ctx.clear(CGRect(x: 0, y: 0, width: big, height: big))
    drawIcon(ctx, pixelSize: big)
    guard let img = ctx.makeImage() else { return nil }
    guard let out = bitmapContext(pixelSize) else { return img }
    out.interpolationQuality = .high
    out.clear(CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    out.draw(img, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    return out.makeImage()
}

func writePNG(_ img: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        print("FAIL encode \(path)"); return
    }
    do { try data.write(to: URL(fileURLWithPath: path)) }
    catch { print("FAIL write \(path): \(error)") }
}

// MARK: - Icon set

let set: [(String, Int)] = [
    ("icon16.png", 16), ("icon16@2x.png", 32),
    ("icon32.png", 32), ("icon32@2x.png", 64),
    ("icon128.png", 128), ("icon128@2x.png", 256),
    ("icon256.png", 256), ("icon256@2x.png", 512),
    ("icon512.png", 512), ("icon1024.png", 1024)
]

for (name, size) in set {
    guard let img = renderIcon(pixelSize: size) else { print("FAIL render \(size)"); continue }
    writePNG(img, outDir + "/" + name)
}
print("icons written")

// MARK: - Raw-byte verification of the 1024 master

func verify(_ path: String) {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let rep = NSBitmapImageRep(data: data), let bd = rep.bitmapData else {
        print("verify: cannot read \(path)"); return
    }
    let spp = rep.samplesPerPixel, row = rep.bytesPerRow
    func px(_ x: Int, _ y: Int, _ label: String) {
        let o = y * row + x * spp
        print(String(format: "  %@ (%d,%d) #%02X%02X%02X a=%d", label, x, y,
                     Int(bd[o]), Int(bd[o + 1]), Int(bd[o + 2]), Int(bd[o + 3])))
    }
    print("verify \(path):")
    px(3, 3, "outside-squircle")
    px(512, 20, "bg-top")
    px(300, 720, "chassis-deep-green")
    px(512, 316, "outer-arc-wave-green")
    px(512, 400, "gap-between-arcs-bg")
    px(512, 458, "inner-arc-wave-green")
    px(512, 600, "gap-above-chassis-bg")
    px(790, 202, "glint-white")
}
verify(outDir + "/icon1024.png")

// MARK: - Preview sheet

func drawImage(_ ctx: CGContext, _ img: CGImage, in rect: CGRect, pixelated: Bool = false) {
    ctx.saveGState()
    ctx.interpolationQuality = pixelated ? .none : .high
    ctx.translateBy(x: rect.minX, y: rect.minY + rect.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
    ctx.restoreGState()
}

func drawText(_ ctx: CGContext, _ s: String, at pt: CGPoint, size: CGFloat,
              weight: NSFont.Weight = .regular,
              color: NSColor = NSColor(srgbRed: 0.28, green: 0.34, blue: 0.31, alpha: 1)) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color
    ]
    NSAttributedString(string: s, attributes: attrs).draw(at: pt)
    NSGraphicsContext.restoreGraphicsState()
}

func fillRounded(_ ctx: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setFillColor(color)
    ctx.fillPath()
}

func makePreview() -> CGImage? {
    let W = 1600, H = 1100
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.translateBy(x: 0, y: CGFloat(H))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setShouldAntialias(true)

    ctx.setFillColor(rgb(0xF2F6F3)); ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(W), height: CGFloat(H)))

    drawText(ctx, "LexiCPE · 新图标", at: CGPoint(x: 64, y: 46), size: 34, weight: .bold,
             color: NSColor(srgbRed: 0.06, green: 0.13, blue: 0.10, alpha: 1))
    drawText(ctx, "沿用 LexiNote / LexiClash / LexiGlow 的图标语言：粉彩圆角底 + 粗笔画双色字形 + 右上白色光点。",
             at: CGPoint(x: 64, y: 96), size: 16)
    drawText(ctx, "字形：网关设备（机身 + 两道发射信号弧），绿色调。",
             at: CGPoint(x: 64, y: 122), size: 16)

    if let big = renderIcon(pixelSize: 512) {
        drawImage(ctx, big, in: CGRect(x: 64, y: 168, width: 512, height: 512))
        drawText(ctx, "1024 / 512", at: CGPoint(x: 64, y: 692), size: 13, color: NSColor(white: 0.45, alpha: 1))
    }

    var x: CGFloat = 624
    for s in [256, 128, 64, 32, 16] {
        if let img = renderIcon(pixelSize: s) {
            drawImage(ctx, img, in: CGRect(x: x, y: 168, width: CGFloat(s), height: CGFloat(s)))
            drawText(ctx, "\(s)", at: CGPoint(x: x, y: 168 + CGFloat(s) + 8), size: 12, color: NSColor(white: 0.45, alpha: 1))
        }
        x += CGFloat(s) + 40
    }

    drawText(ctx, "像素级放大（最近邻）", at: CGPoint(x: 624, y: 420), size: 13, color: NSColor(white: 0.45, alpha: 1))
    if let s16 = renderIcon(pixelSize: 16) { drawImage(ctx, s16, in: CGRect(x: 624, y: 446, width: 160, height: 160), pixelated: true) }
    if let s32 = renderIcon(pixelSize: 32) { drawImage(ctx, s32, in: CGRect(x: 812, y: 446, width: 160, height: 160), pixelated: true) }
    if let s64 = renderIcon(pixelSize: 64) { drawImage(ctx, s64, in: CGRect(x: 1000, y: 446, width: 160, height: 160), pixelated: true) }
    drawText(ctx, "16px", at: CGPoint(x: 624, y: 614), size: 12, color: NSColor(white: 0.45, alpha: 1))
    drawText(ctx, "32px", at: CGPoint(x: 812, y: 614), size: 12, color: NSColor(white: 0.45, alpha: 1))
    drawText(ctx, "64px", at: CGPoint(x: 1000, y: 614), size: 12, color: NSColor(white: 0.45, alpha: 1))

    drawText(ctx, "深色背景", at: CGPoint(x: 1200, y: 420), size: 13, color: NSColor(white: 0.45, alpha: 1))
    fillRounded(ctx, CGRect(x: 1200, y: 446, width: 336, height: 168), 18, rgb(0x16302A))
    var dx: CGFloat = 1224
    for s in [64, 32, 16] {
        if let img = renderIcon(pixelSize: s) {
            drawImage(ctx, img, in: CGRect(x: dx, y: 470, width: CGFloat(s), height: CGFloat(s)))
        }
        dx += CGFloat(s) + 28
    }

    drawText(ctx, "与现有图标并排", at: CGPoint(x: 64, y: 730), size: 16, weight: .semibold,
             color: NSColor(srgbRed: 0.06, green: 0.13, blue: 0.10, alpha: 1))
    let env = ProcessInfo.processInfo.environment
    let family: [(String, String, CGImage?)] = [
        ("LexiNote", env["LEXINOTE_ICON_PATH"] ?? "", nil),
        ("LexiClash", env["LEXICLASH_ICON_PATH"] ?? "", nil),
        ("LexiCPE 新图标", "", renderIcon(pixelSize: 256))
    ]
    var fx: CGFloat = 64
    for (label, path, preset) in family {
        var img = preset
        if img == nil, !path.isEmpty, let ns = NSImage(contentsOfFile: path) {
            img = ns.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        if let img { drawImage(ctx, img, in: CGRect(x: fx, y: 766, width: 200, height: 200)) }
        drawText(ctx, label, at: CGPoint(x: fx, y: 974), size: 14, weight: .medium)
        fx += 232
    }
    return ctx.makeImage()
}

if let sheet = makePreview() {
    writePNG(sheet, designDir + "/icon-preview.png")
    print("preview written")
}
