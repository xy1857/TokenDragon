// swiftc Sources/TokenDragon/DragonArt.swift Scripts/Showcase.swift -o .build/showcase
// .build/showcase Preview/Showcase.png
import AppKit

/// Public artwork. No runtime state, system data or user screenshots are loaded.
@main
struct Showcase {
    let width = 384, height = 120
    let canvas = CGContext(data: nil, width: 1536, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

    static func main() throws {
        let path = CommandLine.arguments.dropFirst().first ?? "Preview/Showcase.png"
        let target = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let art = Showcase()
        art.draw()
        let bitmap = NSBitmapImageRep(cgImage: art.canvas.makeImage()!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: target, options: .atomic)
    }

    func color(_ hex: Int, _ opacity: CGFloat = 1) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: opacity)
    }

    // Draw from top left in four-pixel cells. Sprites use their own integral scale.
    func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ hex: Int, _ opacity: CGFloat = 1) {
        canvas.setFillColor(color(hex, opacity))
        canvas.fill(CGRect(x: x * 4, y: (height - y - h) * 4, width: w * 4, height: h * 4))
    }

    func glow(_ x: Int, _ y: Int, _ radius: Int, _ hex: Int, _ opacity: CGFloat) {
        let stops = [color(hex, opacity), color(hex, 0)] as CFArray
        let gradient = CGGradient(colorsSpace: canvas.colorSpace!, colors: stops, locations: [0,1])!
        let center = CGPoint(x: x * 4, y: (height - y) * 4)
        canvas.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                  endRadius: CGFloat(radius * 4), options: [])
    }

    func star(_ x: Int, _ y: Int, _ r: Int, _ tint: Int) {
        glow(x,y, r*3, tint, 0.42)
        block(x-r, y, 2*r+1, 1, tint)
        block(x, y-r, 1, 2*r+1, tint)
        if r >= 3 { block(x-1, y-1, 3, 3, tint) }
        block(x, y, 1, 1, 0xffffff)
    }

    func sky() {
        let stops = [0x141337, 0x383779, 0x8461b8, 0xf2a1c2].map { color($0) } as CFArray
        let gradient = CGGradient(colorsSpace: canvas.colorSpace!, colors: stops, locations: [0,0.52,0.82,1])!
        canvas.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height * 4),
                                  end: CGPoint(x: 0, y: 110), options: .drawsAfterEndLocation)
        glow(72,51, 110, 0x151541, 0.87)
        glow(315,63, 68, 0x5798ff, 0.65)
        for i in 0..<184 {
            let x = (i * 71 + i*i*3 + i/3) % width
            let y = (57 + i * 41 + i*i * 11 + i/7) % 83
            if x < 160 && y > 34 && y < 79 { continue }
            block(x, y, 1, 1, i % 5 == 0 ? 0x8fffef : 0xfffbf0, CGFloat(2+i%6)/10)
        }
        // Crescent and a short, tapering meteor trail.
        glow(197,24, 23, 0xffda99, 0.28)
        for a in -9...9 {
            for b in -9...9 where a*a + b*b <= 82 && (a-4)*(a-4)+(b+3)*(b+3) > 72 {
                block(197+a,24+b,1,1,0xffe5ad)
            }
        }
        for k in 0..<22 {
            block(121+k*2,27-k,2,1,0x8adaff,CGFloat(22-k)/31)
        }
        star(121,27,2,0xbbffff)
        star(24,23,2,0xffdc90)
        star(76,14,1,0xb0d7ff)
        star(153,34,1,0xa2fff1)
        star(230,33,2,0xffcd8b)
        star(273,15,1,0x8be4ff)
        star(361,26,3,0xffda83)
        star(369,36,1,0x8cfbff)
    }

    func terrain() {
        for (seed, level, shade) in [(20,86,0x695298), (71,95,0x433978), (48,104,0x282554)] {
            for x in 0..<width {
                let a = Double(seed + x)
                let wave = 6 * sin(a / 14) + 3 * cos(a / 7) + 1.3 * sin(a / 2.1)
                let top = level + Int(wave.rounded())
                block(x,top,1,height-top,shade)
            }
        }
        func pine(_ x: Int, _ foot: Int, _ scale: Int, _ shade: Int) {
            for i in 0..<10 {
                let half = (i + 1)/2 - (i%3 == 0 ? 1 : 0)
                let r = max(0, half) * scale
                block(x-r,foot - (12-i)*scale,r*2+1,scale*2,shade)
            }
            block(x,foot-4*scale,scale,5*scale,shade)
        }
        for i in 0..<47 {
            let x = i*51 % 173
            pine(x,109 + i*3%17, i%3 == 0 ? 2 : 1,0x24204a)
        }
        for x in 0..<width {
            let top = x < 160 ? 106 + Int(4*sin(Double(x)*0.084)) : 90
            block(x,top,1,height-top,0x191839)
        }
        for (x,foot,scale) in [(6,110,3),(17,116,2),(49,121,2),(75,116,1),(95,127,2),
                               (113,114,2),(129,114,1),(141,113,2),(152,114,3),(376,106,2),(384,103,3)] {
            pine(x,foot,scale,0x191839)
        }
        for x in 159...368 {
            let y = 90 - (x*31%19 == 0 ? 2 : x*9%7 == 0 ? 1 : 0)
            block(x,y,1,3,0x191839)
        }
    }

    // Hand-lettered, mixed-case seven-row logotype with a two-row descender.
    func lettering() {
        let letters = [
            ["1111111","1111111","0011100","0011100","0011100","0011100","0011100"],
            ["000000","000000","011110","110011","110011","110011","011110"],
            ["110000","110000","110011","110110","111100","110110","110011"],
            ["000000","000000","011110","110011","111111","110000","011111"],
            ["000000","000000","111110","110011","110011","110011","110011"],
            ["1111100","1111110","1100111","1100011","1100111","1111110","1111100"],
            ["00000","00000","11011","11111","11100","11000","11000"],
            ["000000","000000","011110","000011","011111","110011","011111"],
            ["000000","000000","011111","110011","110011","011111","000011","000011","011110"],
            ["000000","000000","011110","110011","110011","110011","011110"],
            ["000000","000000","111110","110011","110011","110011","110011"]
        ]
        for shadow in [true, false] {
            var x = 16
            for (index, glyph) in letters.enumerated() {
                for (row, pattern) in glyph.enumerated() {
                    for (column, bit) in pattern.enumerated() where bit == "1" {
                        let tint = index < 5 ? (row < 6 ? 0xfffcef : 0xe2dfff) : (row < 6 ? 0x82ffe3 : 0x50daca)
                        block(x + column*2, 42 + row*2 + (shadow ? 2 : 0),2,2,shadow ? 0x14143d : tint)
                    }
                }
                x += (glyph[0].count + 1) * 2
            }
        }
    }

    func text(_ label: String, x: Int, y: Int, size: CGFloat, tint: Int) {
        let style: [NSAttributedString.Key:Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold),
            .foregroundColor: NSColor(cgColor: color(tint))!
        ]
        let word = label as NSString
        let bounds = word.size(withAttributes: style)
        let center = CGPoint(x: x * 4, y: (height - y) * 4)
        word.draw(at: CGPoint(x: (center.x - bounds.width/2).rounded(),
                              y: (center.y - bounds.height/2).rounded()), withAttributes: style)
    }

    func evolution() {
        for x in [205,270] {
            for i in -3...3 {
                block(x-abs(i),i+69,2,1,0xffefcc)
            }
        }
        let stages = [(0,1,184,4,0xd5b4ff), (3,30,235,4,0xffb067), (7,220,318,7,0x76e5ff)]
        for (stage, level, center, scale, tint) in stages {
            let side = 52 * scale
            let sprite = DragonArt.still(stage: stage, pose: .idle, size: side)
            let cg = sprite.cgImage(forProposedRect: nil, context: nil, hints: nil)!
            let bounds = CGRect(x: center*4 - side/2, y: 120 - scale*5, width: side, height: side)
            glow(center, 85, 8 * scale, tint, 0.36)
            block(center-scale*4,90,scale*8,1,tint,0.8)
            canvas.draw(cg,in:bounds)
            text("Lv.\(level)",x:center,y:104,size:30,tint:tint)
        }
        star(282,39,2,0xa3fbff)
        star(354,53,1,0xffcc80)
    }

    func draw() {
        canvas.interpolationQuality = .none
        let frame = CGPath(roundedRect: CGRect(x: 0,y: 0,width: width*4,height: height*4),
                           cornerWidth: 44, cornerHeight: 44, transform: nil)
        canvas.addPath(frame)
        canvas.clip()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }
        sky()
        terrain()
        lettering()
        text("1 TOKEN = 1 EXP",x:92,y:71,size:33,tint:0xf9edff)
        star(44,71,2,0x91fff0)
        star(140,71,2,0x91fff0)
        evolution()
        canvas.setLineWidth(5)
        canvas.setStrokeColor(color(0xb3aff8, 0.23))
        canvas.addPath(frame)
        canvas.strokePath()
    }
}
