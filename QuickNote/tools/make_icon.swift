//
//  make_icon.swift
//  用 CoreGraphics 生成 QuickNote 的 App 圖示（深色毛玻璃風格筆記面板）
//  用法：swift make_icon.swift <輸出.iconset 目錄>
//

import AppKit

func drawIcon(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else { fatalError() }

    let s = size
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225

    // 背景：深藍紫漸層圓角方形（macOS 圖示留邊）
    let bg = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bg); ctx.clip()
    let colors = [NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.34, alpha: 1).cgColor,
                  NSColor(calibratedRed: 0.32, green: 0.24, blue: 0.55, alpha: 1).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY),
                           end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    ctx.restoreGState()

    // 中央：半透明白色「筆記面板」
    let panelRect = rect.insetBy(dx: rect.width * 0.18, dy: rect.height * 0.16)
    let panelPath = CGPath(roundedRect: panelRect,
                           cornerWidth: panelRect.width * 0.12,
                           cornerHeight: panelRect.width * 0.12, transform: nil)
    ctx.addPath(panelPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
    ctx.fillPath()

    // 面板上的文字線（等寬筆記感）
    ctx.setFillColor(NSColor(calibratedRed: 0.35, green: 0.36, blue: 0.5, alpha: 1).cgColor)
    let lineH = panelRect.height * 0.055
    let lineX = panelRect.minX + panelRect.width * 0.14
    let widths: [CGFloat] = [0.72, 0.58, 0.66, 0.4]
    for (i, w) in widths.enumerated() {
        let y = panelRect.maxY - panelRect.height * (0.24 + CGFloat(i) * 0.17) - lineH
        let r = CGRect(x: lineX, y: y, width: panelRect.width * w, height: lineH)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: lineH / 2, cornerHeight: lineH / 2, transform: nil))
        ctx.fillPath()
    }

    // 右上角：琥珀色釘選圖釘（呼應 Pin 功能）
    let pinR = rect.width * 0.09
    let pinCenter = CGPoint(x: panelRect.maxX - pinR * 0.2, y: panelRect.maxY - pinR * 0.2)
    ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.25, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: pinCenter.x - pinR, y: pinCenter.y - pinR,
                               width: pinR * 2, height: pinR * 2))

    img.unlockFocus()
    return img
}

func writePNG(_ image: NSImage, pixels: Int, to url: URL) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: url)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let master = drawIcon(size: 1024)
let specs: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (px, name) in specs {
    writePNG(master, pixels: px, to: outDir.appendingPathComponent(name))
}
print("iconset generated at \(outDir.path)")