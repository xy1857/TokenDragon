import SwiftUI
import AppKit

enum DragonPose: String, CaseIterable {
    case idle, feeding, tired, resting, charging, restored, evolving
}

/// Each frame is drawn on the same integer grid. No image files, scaling of
/// individual parts or interpolation between poses are needed.
struct DragonSprite: View {
    let stage: Int
    var pose: DragonPose = .idle
    var silhouette = false
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale

    var body: some View {
        let moving = animated && !silhouette && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 8, paused: !moving)) { clock in
            let frame = moving ? Int(clock.date.timeIntervalSinceReferenceDate * 8) % 32 : 0
            Canvas { context, size in
                let image = DragonArt.sprite(stage: stage, pose: pose, frame: frame, silhouette: silhouette)
                let w = CGFloat(image.width), h = CGFloat(image.height)
                let ratio = min(size.width / w, size.height / h)
                let x = ((size.width - w * ratio) * scale / 2).rounded() / scale
                let y = ((size.height - h * ratio) * scale / 2).rounded() / scale
                let pixelImage = Image(decorative: image, scale: 1).interpolation(.none)
                context.draw(pixelImage, in: CGRect(x: x, y: y, width: w * ratio, height: h * ratio))
            }
        }
        .accessibilityHidden(true)
    }
}

private typealias Ink = UInt32
private let ink: Ink = 0x14132E
private let pearl: Ink = 0xFFFBDE
private let gold: Ink = 0xFFCA55
private let ochre: Ink = 0xC86A38
private let white: Ink = 0xFFFFFF
private let blush: Ink = 0xFF867E

private struct Palette {
    let deep, dark, base, light, flare, membrane: Ink
    init(_ deep: Ink, _ dark: Ink, _ base: Ink, _ light: Ink, _ flare: Ink, _ membrane: Ink) {
        self.deep = deep; self.dark = dark; self.base = base
        self.light = light; self.flare = flare; self.membrane = membrane
    }
    static let stages: [Palette] = [
        .init(0x59459E,0x9481E6,0xCBB7FF,0xFFF9F1,0x6BFEE0,0xA471F6),
        .init(0x5C438C,0x9660DA,0xD299FF,0xFFD4FC,0xFFCF58,0xE26BBB),
        .init(0x165452,0x209F78,0x50DE91,0xBDFF9B,0xFFE65A,0x85DA36),
        .init(0x8E2644,0xCE4435,0xFF8645,0xFFC876,0xFFDF43,0xF95329),
        .init(0x731739,0xBE2348,0xFC4760,0xFF9A82,0xFFD163,0xE76833),
        .init(0x2F366D,0x116D9C,0x12BEC8,0x80FAE7,0xFFEA87,0x3880E9),
        .init(0x382856,0x833083,0xCF50AF,0xFFA0DF,0xFECE68,0xA25BDD),
        .init(0x242C6D,0x2857B8,0x449EFF,0x83F2FF,0xABEFFF,0x38BAEB),
        .init(0x69213F,0xCB342B,0xFF6521,0xFFBC39,0xFFED59,0xFF9A1F),
        .init(0x622944,0xB75B25,0xFFAE17,0xFFF175,0x7EFCFF,0x3967B5),
        .init(0x312678,0x5045C7,0x767AFF,0x92E5FF,0x49FFE7,0x22BDD8),
        .init(0x311C57,0x4C257B,0x8A48DB,0xDC87FF,0xFD65CD,0xBE28BC),
        .init(0x123743,0x126A73,0x21B48F,0x8BF3AF,0xFFE07A,0xC88441),
        .init(0x463086,0x626AC3,0xBCD6FF,0xFFFFFF,0xFFE067,0xB565E7)
    ]
}

/// Small software rasterizer for pixel art. Coordinates increase down and to the right.
private struct Grid {
    let width, height: Int
    var pixels: [Ink]
    var dx = 0, dy = 0
    init(_ width: Int = 52, _ height: Int = 48) {
        self.width = width; self.height = height
        pixels = Array(repeating: 0, count: width * height)
    }
    mutating func dot(_ x: Int, _ y: Int, _ color: Ink) {
        let a = x + dx, b = y + dy
        guard a >= 0, b >= 0, a < width, b < height else { return }
        pixels[b * width + a] = (color << 8) | 255
    }
    mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Ink) {
        for j in 0..<h { for i in 0..<w { dot(x+i, y+j, color) } }
    }
    mutating func oval(_ x: Int, _ y: Int, _ rx: Int, _ ry: Int, _ color: Ink) {
        for j in -ry...ry {
            let s = Int((Double(rx) + 0.25) * sqrt(1 - pow(Double(j)/(Double(ry)+0.3),2)))
            rect(x-s, y+j, s*2+1, 1, color)
        }
    }
    mutating func line(_ c: Ink, _ points: Int...) {
        for i in stride(from: 2, to: points.count, by: 2) {
            let x = points[i-2], y = points[i-1]
            let a = points[i] - x, b = points[i+1] - y
            let n = max(1,abs(a),abs(b))
            for k in 0...n {
                let f = Double(k)/Double(n)
                dot(x + Int((Double(a)*f).rounded()), y + Int((Double(b)*f).rounded()), c)
            }
        }
    }
    mutating func poly(_ c: Ink, _ p: Int...) {
        let rows = stride(from: 1, to: p.count, by: 2).map { p[$0] }
        guard let start = rows.min(), let end = rows.max() else { return }
        for y in start...end {
            var intersections = [Double]()
            var j = p.count-2
            for i in stride(from: 0, to: p.count, by: 2) {
                let a = p[i+1], b = p[j+1]
                if (a <= y && b > y) || (a > y && b <= y) {
                    let part = Double(y-a) / Double(b-a)
                    intersections.append(Double(p[i]) + Double(p[j]-p[i]) * part)
                }
                j = i
            }
            intersections.sort()
            for n in stride(from: 1, to: intersections.count, by: 2) {
                let a = Int(intersections[n-1].rounded()), b = Int(intersections[n].rounded())
                rect(a, y, b-a+1, 1, c)
            }
        }
        var j = p.count-2
        for i in stride(from: 0, to: p.count, by: 2) {
            line(c,p[j],p[j+1],p[i],p[i+1])
            j = i
        }
    }
    mutating func star(_ x: Int, _ y: Int, _ c: Ink, _ r: Int = 2) {
        rect(x-r,y,2*r+1,1,c); rect(x,y-r,1,2*r+1,c)
        if r >= 3 { rect(x-1,y-1,3,3,c) }
        dot(x,y,white)
    }
    mutating func gem(_ x: Int, _ y: Int, _ c: Ink) {
        star(x,y,ink,3); star(x,y,c,2)
    }
    mutating func border(silhouette: Bool = false) {
        let copy = pixels
        for i in copy.indices where copy[i] != 0 {
            let a = i % width, b = i / width
            for u in [i-1,i+1,i-width,i+width] where u >= 0 && u < copy.count {
                if copy[u] == 0 && abs(u % width - a) < 2 { pixels[u] = (ink << 8) | 255 }
            }
            if silhouette { dot(a,b,0x5B5F80) }
        }
    }
    /// Tint the outermost ring and selected highlights as a charge passes.
    mutating func glow(_ color: Ink, row: Int) {
        let copy = pixels
        let light = (color << 8) | 255
        for i in copy.indices where copy[i] != 0 {
            let x = i % width, y = i / width
            if abs(y-row) <= 1, copy[i] != ((ink << 8) | 255) {
                pixels[i] = (white << 8) | 255
            }
            for u in [i-1,i+1,i-width,i+width] where u >= 0 && u < copy.count {
                if copy[u] == 0 && abs(u % width - x) < 2 { pixels[u] = light }
            }
        }
    }
    var cgImage: CGImage {
        let data = pixels.map { $0.bigEndian }.withUnsafeBytes { Data($0) }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width*4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: data as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }
}

private extension Grid {
    mutating func shell(_ p: Palette, cracked: Bool, frame: Int) {
        let y = cracked ? 32 : 17
        if !cracked {
            dx = [0,0,0,0,-1,1,-1,0][frame % 8]
            poly(p.deep,16,33,17,28,21,y+3,24,y,28,y,31,y+3,35,28,36,33,35,39,31,43,21,43,17,39)
            oval(26,32,9,10,p.dark); oval(25,30,8,10,p.base)
            oval(24,29,6,9,p.light)
            poly(p.dark,29,23,31,26,29,29,27,26)
            poly(p.base,20,31,22,28,24,31,22,34)
            gem(28,34,p.flare)
            if frame % 8 > 3 { line(ink,22,20,25,24,24,25,27,27) }
        } else {
            poly(ink,12,y,18,35,21,32,26,36,31,32,34,35,38,32,36,40,32,43,19,43,14,40)
            poly(0xA887D6,14,y+2,18,36,21,33,26,37,31,33,34,36,37,34,35,40,31,42,19,42,15,39)
            poly(pearl,14,y+2,18,36,21,33,26,37,31,33,34,36,31,40,19,40,15,38)
            star(23,38,p.dark,1); dot(28,39,p.base)
        }
        dx = 0
    }

    mutating func wing(_ p: Palette, stage: Int, beat: Int, folded: Bool) {
        let span = [0,0,0,0,0,0,0,0,1,3,2,3,4,5][stage]
        let x = (folded ? 38 : 42 + span)
        let y = (folded ? 24 : 16 - span + beat)
        let z = folded ? 41 : x + 2
        // Arched wing with separate membrane, leading edge, ribs and barbs.
        poly(ink,25,30,31,y+3,x,y-2,x-1,y+5,z,29,x-5,27,x-6,31,34,30,30,35)
        poly(p.deep,27,30,32,y+4,x-1,y,x-2,y+6,z-2,27,x-6,26,x-7,30,34,29,30,33)
        if !folded {
            poly(p.membrane,30,27,x-3,y+3,x-7,26,34,28)
            poly(p.membrane,x-2,y+4,z-3,26,x-5,24)
            line(p.light,29,25,33,y+4,x-1,y)
            line(p.base,29,26,34,y+5,x-2,y+2)
            line(p.dark,x-2,y+3,x-6,26)
            line(p.flare,x-4,y+5,x-6,21)
            if stage >= 8 {
                poly(gold,x-2,y,x+1,y-4,x,y+2); dot(x,y-2,pearl)
            }
            if stage == 9 { line(p.flare,x-4,y+5,x-8,22,x-4,21,x-9,27) }
            if stage == 10 { star(x-3,21,pearl,1); dot(x-8,24,pearl) }
            if stage == 11 { oval(x-6,21,3,2,ink); star(x-6,21,p.flare,1) }
            if stage >= 12 {
                line(gold,x-1,y+4,z-2,27,x-6,25,x-7,29,35,29)
                gem(x-1,y+2,p.flare)
            }
        } else {
            line(p.base,28,28,34,26,38,24)
            line(p.membrane,32,28,37,26)
        }
    }

    mutating func tail(_ p: Palette, stage: Int, wag: Int) {
        let y = 33 + wag
        poly(ink,27,34,35,38,41,37,45,y,46,y-2,48,y,46,38,41,42,33,43,28,41)
        poly(p.dark,29,36,36,39,42,37,46,y,47,y,45,38,40,41,34,42,28,40)
        line(p.base,34,39,40,39,45,36,46,y)
        line(p.light,36,39,41,38,45,y+2)
        if stage >= 4 {
            poly(p.deep,34,37,37,34,38,38); dot(37,36,p.light)
            poly(p.dark,39,37,40,34,42,37); dot(40,35,p.light)
        }
        if [3,8,13].contains(stage) {
            poly(p.dark,45,y,43,y-3,46,y-5,47,y-9,50,y-4,49,y)
            poly(p.flare,46,y,45,y-3,48,y-6,48,y)
            dot(47,y-2,white)
        } else if stage >= 5 {
            star(46,y-2,stage < 7 ? gold : p.flare,stage > 9 ? 3 : 2)
        }
    }

    mutating func torso(_ p: Palette, stage: Int, low: Bool) {
        let t = low ? 3 : 0
        oval(25,35+t/2,10,8-t/2,ink)
        oval(25,35+t/2,9,7-t/2,p.dark)
        oval(23,34+t/2,8,7-t/2,p.base)
        oval(22,36+t/2,6,6-t/2,ochre)
        oval(22,35+t/2,6,6-t/2,0xFFDA85)
        oval(21,35+t,4,4,pearl)
        line(0xF3B76A,18,37+t,22,38+t,25,37+t)
        if stage >= 9 { line(gold,16,31+t,23,35+t,31,30+t); gem(23,35+t,p.flare) }
        // Far foot, near haunch, and curled front paw.
        oval(16,42,5,2,ink); oval(16,42,4,1,p.dark)
        rect(13,42,2,1,pearl); dot(16,42,pearl)
        oval(31,38+t/2,5,5-t/2,p.deep); oval(31,38+t/2,4,4-t/2,p.dark)
        oval(30,37+t/2,3,2,p.base); line(p.light,29,36+t/2,31,36+t/2)
        oval(29,42,5,2,ink); oval(29,42,4,1,p.base)
        rect(26,42,2,1,pearl); dot(29,42,pearl)
        oval(27,35+t,3,2,p.deep); oval(27,34+t,2,2,p.base)
        line(p.light,25,34+t,27,33+t); dot(25,36+t,pearl)
    }

    mutating func horns(_ p: Palette, stage: Int) {
        if stage == 2 {
            line(p.deep,18,17,19,12)
            poly(p.dark,18,14,14,14,12,10,16,11)
            poly(p.light,19,14,21,10,25,9,23,13)
        } else if stage == 3 {
            poly(p.dark,15,17,18,12,18,8,22,13,22,17)
            poly(gold,17,16,19,11,21,15)
        } else if stage == 4 {
            poly(p.deep,13,17,12,12,17,14,20,10,23,15,29,12,26,19)
            line(p.light,15,14,16,15,20,12)
        } else if stage >= 5 {
            let color: Ink = stage == 11 ? p.flare : gold
            let base: Ink = stage == 11 ? p.dark : ochre
            let offset = stage == 5 ? 4 : 0
            let rise = stage > 7 ? 3 : 0
            poly(ink,11+offset,17,10+offset,9-rise,17+offset,15,17+offset,18)
            poly(base,12+offset,16,11+offset,11-rise,16+offset,16)
            line(color,12+offset,15,11+offset,11-rise,14+offset,15)
            dot(11+offset,11-rise,white)
            if stage >= 6 {
                let x = stage >= 8 ? 31 : 28
                poly(ink,20,15,24,12,x,7-rise,x-2,13,25,18)
                poly(base,22,15,x-1,9-rise,x-3,13,25,17)
                poly(color,22,15,x-2,10-rise,x-4,13,24,15)
                line(pearl,23,14,27,11)
                if stage == 12 {
                    line(gold,27,11,31,10,34,7); line(gold,26,11,25,6,23,4)
                    dot(34,6,pearl); dot(22,4,pearl)
                }
            }
            switch stage {
            case 8:
                poly(0xFD5026,13,16,17,9,17,6,21,10,23,9,21,15)
                poly(gold,15,16,18,9,20,14)
            case 9:
                poly(gold,14,15,20,5,20,10,25,9,18,16)
                line(pearl,16,14,20,9,19,12)
            case 10:
                star(19,8,p.flare,3); star(34,8,gold,1)
            case 11:
                oval(18,7,5,4,p.flare); oval(18,7,4,3,ink)
                star(18,7,pearl,1)
            case 13:
                line(gold,8,5,12,3,27,3,32,5,27,7,12,7,8,5)
                line(pearl,13,3,18,3)
                star(19,5,white,2)
                poly(gold,13,13,13,9,16,11,19,7,22,11,25,9,23,14)
            default: break
            }
        }
    }

    mutating func head(_ p: Palette, stage: Int, pose: DragonPose, frame: Int) {
        horns(p,stage: stage)
        // The profile has a round brow, an upturned snout, and a fin-like ear.
        oval(19,23,11,9,ink); oval(19,23,10,8,p.dark)
        oval(18,22,9,7,p.base)
        poly(p.light,10,20,13,16,17,15,21,15,24,17,16,17,12,20)
        rect(13,17,3,1,white); dot(11,19,white)
        poly(ink,23,20,27,17,33,16,31,22,28,24,25,24)
        poly(p.light,24,20,28,18,32,17,30,21,27,23)
        poly(p.deep,25,21,31,18,29,21,26,23)
        line(p.membrane,26,21,29,20)
        if stage >= 4 {
            poly(p.dark,25,26,32,23,29,27,32,28,24,30)
            line(p.light,27,26,30,25)
        }
        if stage >= 7 { star(29,23,stage == 11 ? p.flare : gold,1) }
        if stage >= 9 { gem(18,16,p.flare) }
        if stage == 1 {
            poly(ink,13,17,15,13,21,12,25,15,22,17,19,15,17,17)
            poly(pearl,15,15,16,14,21,13,23,15,22,16,19,14,17,16)
        }
        // Muzzle, smile and fangs.
        oval(12,27,8,5,ink); oval(12,27,7,4,p.base)
        poly(0xF0B56B,6,28,10,29,17,28,20,27,23,28,19,31,10,31)
        poly(pearl,6,28,11,28,17,27,21,27,18,30,10,30)
        rect(6,25,4,1,p.light); rect(8,24,4,1,p.light)
        rect(8,26,2,1,ink); dot(11,26,p.deep)
        if pose == .feeding || pose == .restored {
            poly(ink,5,28,10,28,16,27,14,30,7,30)
            rect(8,29,5,1,blush); dot(11,28,pearl)
        } else {
            line(ink,6,28,10,29,14,29,16,28,17,28)
            dot(14,30,white)
        }
        let shut = pose == .resting || pose == .tired || frame == 22 || frame == 23
        if shut {
            line(ink,15,23,17,24,19,24,21,23)
            if pose == .tired { dot(22,24,0x80EBFF); rect(22,25,2,1,0x80EBFF) }
        } else if pose == .feeding {
            line(ink,15,24,17,22,19,22,21,24); rect(17,23,3,1,ink)
        } else {
            oval(18,23,3,3,ink); rect(16,20,5,6,ink)
            rect(16,24,4,2,p.deep); rect(17,25,3,1,p.flare)
            rect(16,21,2,2,white); dot(19,23,white)
            if pose == .charging { line(ink,15,21,20,18); rect(16,24,3,1,p.flare) }
            if pose == .restored { star(17,22,gold,2) }
        }
        rect(21,26,4,1,blush); rect(22,25,2,1,blush)
        dot(23,25,0xFFD4A9)
        if stage == 12 {
            line(gold,12,28,7,31,3,30,3,28)
            line(gold,19,29,14,34,9,34,8,32)
        }
    }

    mutating func render(stage: Int, pose: DragonPose, frame: Int, silhouette: Bool) {
        let p = Palette.stages[stage]
        let low = pose == .resting || pose == .tired
        let strong = pose == .restored || pose == .charging || pose == .evolving
        let breath = [0,0,0,-1,-1,-1,-1,0][frame/2 % 8]
        let beat = [0,-1,-2,-1,0,1,2,1][frame % 8]
        let wag = [0,-1,-2,-2,-1,0,1,1][frame/2 % 8]
        let bob = (strong ? min(0,beat) : breath) + (pose == .charging ? 1 : 0)
        let shift = stage == 1 ? 6 : pose == .restored || pose == .feeding ? 4 : 0
        let headY = (pose == .resting ? 9 : pose == .tired ? 5 : 0) + bob
        if stage == 0 {
            shell(p,cracked:false,frame:frame)
        } else {
            if stage == 1 {
                oval(26,32,8,6,p.dark)
                oval(24,33,6,5,p.base)
                oval(23,34,4,5,pearl)
            } else {
                tail(p,stage:stage,wag:low ? 1 : wag)
                if stage >= 7 {
                    wing(p,stage:stage,beat:strong ? beat : breath,folded:low)
                }
                torso(p,stage:stage,low:low)
            }
            dx = shift; dy = headY
            head(p,stage:stage,pose:pose,frame:frame)
            dx = 0; dy = 0
            if stage == 1 {
                shell(p,cracked:true,frame:frame)
                oval(31,33,2,1,p.base)
                dot(30,34,p.light); dot(32,34,p.light)
            }
        }
        border(silhouette:silhouette)
        guard !silhouette else { return }
        if stage >= 10 && !low {
            star(4,15+breath,p.flare,frame%8 < 4 ? 1 : 2)
            star(41,7-breath,gold,frame%8 < 4 ? 2 : 1)
            dot(6,10,pearl)
        }
        switch pose {
        case .idle: break
        case .resting, .tired:
            line(p.light,6,22+breath,9,22+breath,6,25+breath,9,25+breath)
            line(p.light,11,17,13,17,11,19,13,19)
        case .feeding:
            let t = frame%8
            if t >= 5 { glow(p.flare,row:43-(t-5)*15) }
            star(2+t,33-t/2,p.flare,t < 4 ? 2 : 1)
            star(34,10-breath,gold); star(42,36+breath,p.flare,1)
        case .charging, .evolving:
            if pose == .evolving || frame % 8 >= 5 {
                glow(pose == .charging ? 0x81FFD5 : gold,row:45-6*(frame%8))
            }
            for i in 0..<8 {
                let age = (frame + i*3)%16
                let x = 4 + i*6, y = 45-age*2
                rect(x,y,1,2+i%3,pose == .charging ? 0x81FFD5 : gold)
                dot(x,y,white)
            }
            line(p.flare,7,44,12,46,38,46,44,44)
            if pose == .evolving { star(35,13+beat,gold,3); star(8,12-beat,p.flare,3) }
        case .restored:
            let y = 29+headY
            poly(0xFF6C2E,10,y,1,y-5,3,y-1,0,y+3,8,y+1)
            poly(gold,10,y,3,y-2,5,y,2,y+2)
            line(pearl,10,y,6,y)
            star(34,7+beat,gold); star(45,13-beat,white)
        }
    }
}

enum DragonArt {
    private static let cache: NSCache<NSString,CGImage> = {
        let cache = NSCache<NSString,CGImage>()
        cache.countLimit = 180
        return cache
    }()

    fileprivate static func sprite(stage: Int, pose: DragonPose, frame: Int, silhouette: Bool) -> CGImage {
        let stage = min(13,max(0,stage)), frame = frame & 31
        let key = "\(stage).\(pose.rawValue).\(frame).\(silhouette)" as NSString
        if let image = cache.object(forKey:key) { return image }
        var grid = Grid()
        grid.render(stage:stage,pose:pose,frame:frame,silhouette:silhouette)
        let image = grid.cgImage
        cache.setObject(image,forKey:key)
        return image
    }

    /// A separate mini portrait keeps the eye, ear and outline legible on the menu bar.
    static func menuIcon(stage: Int, pose: DragonPose, frame: Int) -> NSImage {
        let stage = min(13,max(0,stage))
        let p = Palette.stages[stage]
        let sleep = pose == .resting || pose == .tired
        var g = Grid(20,18)
        g.dy = sleep ? 1 : (frame & 3 < 2 ? 0 : -1)
        if stage == 0 {
            g.oval(10,10,5,5,p.dark); g.oval(9,9,4,5,p.base)
            g.oval(9,8,3,4,p.light); g.star(11,11,p.dark,2)
        } else {
            if stage >= 5 { g.poly(gold,6,6,5,3,9,6) }
            if stage >= 6 { g.poly(gold,11,6,15,2,14,6) }
            g.oval(9,10,6,5,p.dark); g.oval(9,9,5,4,p.base)
            g.line(p.light,5,8,7,6,11,6)
            g.poly(p.light,13,8,18,6,16,10,14,11)
            g.line(p.deep,14,10,17,8)
            g.oval(6,12,4,3,p.base); g.rect(3,13,8,2,pearl)
            g.line(ink,3,13,7,13,8,12); g.dot(4,11,ink)
            g.rect(12,12,2,1,blush)
            if sleep || frame & 15 == 13 {
                g.line(ink,8,10,9,11,10,11,11,10)
            } else {
                g.rect(8,8,4,4,ink); g.rect(9,8,2,2,white)
                g.dot(10,11,p.flare)
            }
            if stage >= 9 { g.star(10,5,p.flare,1) }
            if pose == .restored || pose == .charging || pose == .evolving { g.star(3,5,gold,2) }
        }
        g.dy = 0; g.border()
        return NSImage(cgImage:g.cgImage,size:NSSize(width:20,height:18))
    }

    static func still(stage: Int, pose: DragonPose, size: Int) -> NSImage {
        let image = sprite(stage:stage,pose:pose,frame:0,silhouette:false)
        return rendered(size:size,image:image,icon:false)
    }

    static func appIcon(size: Int) -> NSImage {
        let image = sprite(stage:10,pose:.idle,frame:0,silhouette:false)
        return rendered(size:size,image:image,icon:true)
    }

    private static func rendered(size: Int, image: CGImage, icon: Bool) -> NSImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,
                                space:colorSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .none
        let side = CGFloat(size)
        let square = CGRect(x:0,y:0,width:side,height:side)
        if icon {
            let bounds = square.insetBy(dx:side * 0.074,dy:side * 0.074)
            let corner = side * 0.195
            let shape = CGPath(roundedRect:bounds,cornerWidth:corner,cornerHeight:corner,transform:nil)
            context.addPath(shape); context.clip()
            let colors = [CGColor(red:0.2,green:0.20,blue:0.52,alpha:1),
                          CGColor(red:0.055,green:0.06,blue:0.18,alpha:1)] as CFArray
            let sky = CGGradient(colorsSpace:colorSpace,colors:colors,locations:[0,1])!
            context.drawLinearGradient(sky,start:CGPoint(x:0,y:side),end:CGPoint(x:side,y:0),options:[])
            context.setStrokeColor(CGColor(gray:1,alpha:0.32))
            context.setLineWidth(side*0.012); context.addPath(shape); context.strokePath()
            context.setFillColor(CGColor(red:0.19,green:0.18,blue:0.58,alpha:1))
            context.fillEllipse(in:CGRect(x:side*0.22,y:side*0.14,width:side*0.56,height:side*0.07))
        }
        let width = icon ? side*0.83 : side
        let height = width * CGFloat(image.height) / CGFloat(image.width)
        let target = CGRect(x:(side-width)/2,y:(side-height)/2,width:width,height:height)
        context.draw(image,in:target)
        return NSImage(cgImage:context.makeImage()!,size:square.size)
    }
}
