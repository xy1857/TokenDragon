import AppKit

/// Use the exact Swift renderer for both desktop shells. Rows are DragonPose.allCases.
@main
struct WebArt {
    static func png(_ image: CGImage) -> Data {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    }

    static func main() throws {
        let icons = URL(fileURLWithPath: "desktop/src-tauri/icons", isDirectory: true)
        for side in [32, 128, 256, 512] {
            let data = png(DragonArt.appIcon(size: side).cgImage(forProposedRect: nil, context: nil, hints: nil)!)
            let names = [32:"32x32.png",128:"128x128.png",256:"128x128@2x.png",512:"icon.png"]
            try data.write(to: icons.appendingPathComponent(names[side]!))
            if side == 256 {
                var ico = Data([0,0,1,0,1,0, 0,0,0,0,1,0,32,0])
                for n in [data.count,22] {
                    var field = UInt32(n).littleEndian
                    withUnsafeBytes(of: &field) { ico.append(contentsOf: $0) }
                }
                ico.append(data)
                try ico.write(to: icons.appendingPathComponent("icon.ico"))
            }
        }
        for stage in 0..<14 {
            let ctx = CGContext(data: nil, width: 52 * 32, height: 48 * 7, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .none
            for (row, pose) in DragonPose.allCases.enumerated() {
                for frame in 0..<32 {
                    let sprite = DragonArt.sprite(stage: stage, pose: pose, frame: frame, silhouette: false)
                    ctx.draw(sprite, in: CGRect(x: frame * 52, y: (6 - row) * 48, width: 52, height: 48))
                }
            }
            try png(ctx.makeImage()!).write(to: URL(fileURLWithPath: "desktop/ui/art/\(stage).png"))
        }
    }
}
