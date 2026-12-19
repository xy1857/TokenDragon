// swiftc Sources/TokenDragon/DragonArt.swift Scripts/ExportArt.swift -o .build/export-art
// .build/export-art .build/art
import AppKit

@main
struct ExportArt {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: export-art <output-directory>\n".utf8))
            exit(64)
        }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let iconset = directory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let side = points * scale
                let filename = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                let image = cg(DragonArt.appIcon(size: side))
                try save(image, at: iconset.appendingPathComponent(filename), width: side, height: side)
            }
        }
        try save(gallery(), at: directory.appendingPathComponent("Gallery.png"), width: 1232, height: 740)
    }

    static func cg(_ image: NSImage) -> CGImage {
        image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }

    static func save(_ image: CGImage, at url: URL, width: Int, height: Int) throws {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              let check = NSBitmapImageRep(data: data),
              check.pixelsWide == width, check.pixelsHigh == height else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        try data.write(to: url, options: .atomic)
    }

    static func gallery() -> CGImage {
        let ctx = CGContext(data: nil, width: 1232, height: 740, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.setFillColor(CGColor(red: 0.077, green: 0.079, blue: 0.17, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1232, height: 740))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }

        let accent = NSColor(srgbRed: 0.44, green: 0.95, blue: 0.91, alpha: 1)
        func label(_ content: String, x: CGFloat, y: CGFloat, size: CGFloat, color: NSColor, centered: Bool = false) {
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: color
            ]
            let text = content as NSString
            let left = centered ? x - text.size(withAttributes: style).width / 2 : x
            text.draw(at: CGPoint(x: left.rounded(), y: y), withAttributes: style)
        }
        ctx.draw(cg(DragonArt.appIcon(size: 72)), in: CGRect(x: 30, y: 654, width: 72, height: 72))
        label("TokenDragon", x: 116, y: 671, size: 34, color: .white)
        label("算力小龙   /   成长图鉴", x: 362, y: 677, size: 21, color: accent)
        for index in 0..<7 {
            let menu = DragonArt.menuIcon(stage: index + 7, pose: .idle, frame: 0)
            ctx.draw(cg(menu), in: CGRect(x: 815 + index * 56, y: 672, width: 40, height: 36))
        }
        let levels = [1, 5, 15, 30, 60, 100, 150, 220, 300, 420, 500, 650, 820, 1000]
        let captions = ["龙蛋", "破壳幼龙", "萌芽龙", "火苗龙", "赤鳞龙", "独角龙", "双角龙",
                        "飞翼龙", "烈焰龙", "雷霆龙", "星翼龙", "虚空龙", "远古神龙", "创世龙",
                        "待机", "进食", "疲倦", "休息", "蓄力", "复活", "进化"]
        for index in captions.indices {
            let pose = index < 14 ? DragonPose.idle : DragonPose.allCases[index - 14]
            let sprite = DragonArt.still(stage: index < 14 ? index : 10, pose: pose, size: 156)
            let x = CGFloat(112 + (index % 7) * 168)
            let y = CGFloat(446 - (index / 7) * 210)
            let card = CGRect(x: x - 78, y: y, width: 156, height: 196)
            ctx.setFillColor(CGColor(red: 0.13, green: 0.14, blue: index < 14 ? 0.28 : 0.34, alpha: 1))
            ctx.addPath(CGPath(roundedRect: card, cornerWidth: 17, cornerHeight: 17, transform: nil))
            ctx.fillPath()
            ctx.draw(cg(sprite), in: CGRect(x: x - 78, y: y + 40, width: 156, height: 156))
            let prefix = index < 14 ? "Lv.\(levels[index])  " : ""
            label(prefix + captions[index], x: x, y: y + 15, size: 17,
                  color: index < 14 ? .white : accent, centered: true)
        }
        return ctx.makeImage()!
    }
}
