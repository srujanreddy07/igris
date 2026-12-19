import CoreGraphics
import Foundation

/// Original vector artwork shared between the app icon and the window.
enum Artwork {
    static func color(_ rgb: Int, _ opacity: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: opacity)
    }

    static func canvas(_ width: Int, _ height: Int, _ paint: (CGContext) -> Void) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        paint(context)
        return context.makeImage()!
    }

    static func gradient(_ ctx: CGContext, colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func glow(_ ctx: CGContext, _ center: CGPoint, _ radius: CGFloat, _ rgb: Int, _ alpha: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: [color(rgb, alpha), color(rgb, 0)] as CFArray, locations: nil)!
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }


    // Original faceted knight illustration. A 1,000-unit design grid keeps
    // the menu emblem and high-resolution icon consistent with the banner.
    private static func knight(_ c: CGContext, center: CGPoint, size: CGFloat, simple: Bool = false) {
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.scaleBy(x: size / 1000, y: size / 1000)
        c.translateBy(x: -500, y: -500)
        defer { c.restoreGState() }

        func plate(_ colorValue: Int, _ points: [CGFloat], _ alpha: CGFloat = 1) {
            c.beginPath()
            c.move(to: CGPoint(x: points[0], y: points[1]))
            for i in stride(from: 2, to: points.count, by: 2) {
                c.addLine(to: CGPoint(x: points[i], y: points[i + 1]))
            }
            c.closePath()
            c.setFillColor(color(colorValue, alpha))
            c.fillPath()
        }
        func ribbon(_ rgb: Int, _ start: CGPoint, _ coords: [CGFloat]) {
            c.beginPath()
            c.move(to: start)
            for i in stride(from: 0, to: coords.count, by: 6) {
                c.addCurve(to: .init(x: coords[i+4], y: coords[i+5]),
                           control1: .init(x: coords[i], y: coords[i+1]),
                           control2: .init(x: coords[i+2], y: coords[i+3]))
            }
            c.closePath()
            c.setFillColor(color(rgb))
            c.fillPath()
        }
        // Swept horsehair plume, built up from dark shadow to firelit edge.
        ribbon(0x5D0929, .init(x: 451, y: 343), [
            397,45,646,7,811,116, 921,196,1048,353,1210,235,
            1102,347,963,371,876,305, 938,372,1015,430,1112,433,
            874,533,676,173,538,365])
        ribbon(0xA80B38, .init(x: 460, y: 322), [
            402,71,630,54,782,123, 947,197,916,321,1172,258,
            983,407,848,256,751,229, 673,206,565,202,529,328])
        ribbon(0xF3324B, .init(x: 449, y: 271), [
            396,44,659,-31,862,119, 955,187,1020,217,1115,187,
            945,281,803,106,698,123, 590,131,521,172,480,286])
        ribbon(0xFF8194, .init(x: 459, y: 191), [
            533,23,719,42,834,113, 705,58,542,86,459,191])
        ribbon(0xCD1137, .init(x: 516, y: 163), [
            824,-18,890,500,1174,359, 952,527,826,239,675,222,
            627,219,550,192,516,264])
        ribbon(0xFF5368, .init(x: 567, y: 136), [
            737,30,908,415,1101,367, 883,408,778,107,567,136])
        if !simple {
            ribbon(0xFF7388, .init(x: 488, y: 138), [
                574,-29,769,26,892,69, 661,6,580,49,488,138])
            ribbon(0x96214A, .init(x: 548, y: 258), [
                714,99,830,452,1009,479, 880,477,712,257,548,258])
        }
        // Layered pauldrons and gorget.
        for side in [-1, 1] {
            c.saveGState()
            if side == -1 { c.translateBy(x: 1000, y: 0); c.scaleBy(x: -1, y: 1) }
            let steel = side == -1 ? 0x4A4C81 : 0x402B66
            let edge = side == -1 ? 0xB2C5FF : 0xCC8BFF
            plate(0x090A1B,[482,663,694,643,743,716,876,606,1022,782,1179,1008,491,1090])
            plate(0x211B40,[661,777,891,533,866,666,1110,769,961,798,876,1001,611,1020])
            plate(steel,[685,748,892,535,866,668,774,739,750,845])
            plate(edge,[683,751,892,532,847,603,784,679])
            plate(0x12132F,[760,829,875,661,1119,782,900,777,850,937])
            plate(0x625098,[771,816,882,656,1090,758,883,693])
            plate(0xA986EC,[813,758,881,655,1049,734,886,675])
            plate(0x0D1027,[473,682,768,616,682,831,577,991,495,1001])
            plate(steel,[500,875,714,696,665,833,500,948])
            plate(edge,[506,880,694,743,663,791])
            plate(0x191736,[506,933,744,824,615,1001,504,1068])
            plate(0x755FB6,[492,964,742,826,709,861])
            plate(0x16172B,[480,797,732,559,647,781,500,890])
            plate(steel,[478,814,714,623,649,732,497,858])
            plate(0x9C87DB,[500,833,692,687,668,717])
            c.restoreGState()
        }
        // Skull and long face guard.
        plate(0x070714,[500,181,651,263,730,424,690,650,604,768,500,864,395,766,294,619,280,405,347,265])
        for side in [-1,1] {
            c.saveGState()
            if side == -1 { c.translateBy(x: 1000, y: 0); c.scaleBy(x: -1, y: 1) }
            let steel = side == -1 ? 0x3A416B : 0x261D46
            let bright = side == -1 ? 0x8290D3 : 0x6E55A1
            let rim = side == -1 ? 0xC6D8FF : 0xD69DFF
            plate(steel,[500,214,642,278,692,447,582,518,497,456])
            plate(bright,[500,212,646,275,693,416,648,354])
            plate(rim,[501,206,641,261,668,323,636,282])
            plate(0x0F1027,[511,335,614,318,631,419,511,527])
            // Upswept horns are separate from the brow.
            plate(0x100D25,[582,468,752,307,812,144,801,385,707,537,653,699])
            plate(steel,[604,443,744,304,812,144,774,424,675,505])
            plate(bright,[745,301,812,142,768,351,610,449])
            plate(rim,[604,448,744,298,814,141,762,313])
            plate(0x070716,[715,444,784,340,773,424,699,558])
            // Brow, eye sockets and luminous slits.
            plate(0x100F22,[501,434,758,342,692,519,504,617])
            plate(steel,[511,448,765,338,682,454,534,536])
            plate(bright,[523,458,765,338,727,383,557,504])
            plate(rim,[531,451,765,337,718,369,565,458])
            plate(0x060610,[518,556,711,432,672,581,576,664])
            glow(c, .init(x: 604, y: 526), 134, 0x7736FF, 0.7)
            plate(0x9F6BFF,[536,565,703,453,641,544,590,560])
            plate(0xEFDBFF,[545,558,680,475,637,528,585,550])
            plate(0xFFFFFF,[567,544,658,492,626,524])
            // Cheeks, jaw, lower mask vents.
            plate(steel,[560,605,694,527,622,733,500,850,525,673])
            plate(bright,[564,602,704,510,632,643,617,717,539,790])
            plate(rim,[558,595,703,512,653,565])
            plate(0x121027,[558,609,637,583,547,755])
            plate(0x08091B,[584,617,609,603,553,715])
            plate(0x0E0D20,[627,656,746,454,685,653,624,768])
            plate(bright,[746,451,681,655,635,725,696,532])
            plate(rim,[737,479,679,650,665,669])
            plate(0x050715,[506,612,540,592,536,738,504,827])
            plate(steel,[501,467,562,584,528,718,498,852])
            plate(bright,[501,469,547,580,511,629])
            plate(rim,[508,559,522,583,502,781])
            c.restoreGState()
        }
        plate(0x0B0B25,[495,91,554,235,579,370,500,563,422,376,447,233])
        plate(0x545780,[495,91,500,514,442,356])
        plate(0xA0AEF4,[495,91,484,322,446,353])
        plate(0x2F2754,[496,110,555,354,500,506])
        plate(0xA68EDC,[496,95,563,356,546,316])
        plate(0x1A1437,[408,318,497,395,588,320,500,534])
        plate(0xB4A0EE,[408,319,497,394,588,320,501,427])
        plate(0xB32E60,[500,300,531,370,500,413,474,370])
        plate(0xFF859E,[500,300,504,374,474,370])
        plate(0xFA3459,[500,300,531,370,505,369])
        plate(0xFFFFFF,[497,314,496,347,481,368])
        glow(c, .init(x: 500, y: 357), 72, 0xFB1F62, 0.36)
        plate(0x584480,[451,914,500,872,550,914,499,999])
        plate(0xCEA0FF,[467,917,500,879,531,918,500,959])
        plate(0x6314E5,[484,919,500,895,514,920,500,954])
    }

    static func paintEmblem(_ c: CGContext, at position: CGPoint, width: CGFloat, template: Bool = false) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: position.x - width / 2, y: position.y - width / 2)
        c.scaleBy(x: width / 100, y: width / 100)
        c.setFillColor(color(template ? 0 : 0xFFFFFF))
        func piece(_ pairs: [CGFloat]) {
            c.beginPath()
            c.move(to: .init(x: pairs[0], y: pairs[1]))
            for i in stride(from: 2, to: pairs.count, by: 2) {
                c.addLine(to: .init(x: pairs[i], y: pairs[i+1]))
            }
            c.closePath()
            c.fillPath()
        }
        piece([50,1,66,27,50,46,34,27])
        piece([2,12,45,54,47,98,22,78,16,58,34,69,33,57,9,44])
        piece([98,12,55,54,53,98,78,78,84,58,66,69,67,57,91,44])
    }

    static func icon(_ pixels: Int) -> CGImage {
        canvas(pixels, pixels) { c in
            let scale = CGFloat(pixels) / 1024
            c.scaleBy(x: scale, y: scale)
            let shape = CGPath(roundedRect: .init(x: 100, y: 100, width: 824, height: 824),
                               cornerWidth: 187, cornerHeight: 187, transform: nil)
            c.saveGState()
            c.setShadow(offset: .init(width: 0, height: -11 * scale), blur: 23 * scale, color: color(0x0A061B, 0.45))
            c.addPath(shape)
            c.setFillColor(color(0x25183E))
            c.fillPath()
            c.restoreGState()
            c.addPath(shape)
            c.clip()
            gradient(c, colors: [color(0x08091B), color(0x432181), color(0x14142E)],
                     from: .init(x: 0, y: 100), to: .init(x: 55, y: 920))
            glow(c, .init(x: 339, y: 490), 465, 0x5E5AFF, 0.88)
            glow(c, .init(x: 760, y: 599), 354, 0xA83AFE, 0.84)
            if pixels <= 32 {
                paintEmblem(c, at: .init(x: 512, y: 507), width: 635)
            } else {
                knight(c, center: .init(x: 487, y: 537), size: 880, simple: true)
            }
            c.setStrokeColor(color(0xD8CDFF, 0.37))
            c.setLineWidth(10)
            c.addPath(shape)
            c.strokePath()
        }
    }

    static let panorama = canvas(1800, 540) { c in
        c.scaleBy(x: 2.5, y: 2.5)
        gradient(c, colors: [color(0x0A0B1D), color(0x211941), color(0x352667)],
                 from: .init(x: 32, y: 0), to: .init(x: 677, y: 230))
        glow(c, .init(x: 472, y: 149), 225, 0x6F48EF, 0.78)
        glow(c, .init(x: 551, y: 126), 144, 0xA36DFA, 0.66)
        glow(c, .init(x: 711, y: 191), 111, 0xCE285C, 0.49)
        var seed: UInt64 = 29
        func random() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 32) / CGFloat(UInt32.max)
        }
        for radius: CGFloat in [102, 108, 124, 162] {
            c.setLineWidth(radius == 108 ? 1.2 : 0.5)
            c.setStrokeColor(color(0xD5BCFF, 0.24))
            c.strokeEllipse(in: .init(x: 500-radius, y: 121-radius, width: radius*2, height: radius*2))
        }
        for _ in 0..<220 {
            let x = random() * 720, y = random() * 198, d = random() * 1.5
            c.setFillColor(color(0xEDDEFF, x < 250 ? 0.15 : 0.2 + 0.7 * random()))
            c.fillEllipse(in: .init(x: x, y: y, width: d, height: d))
        }
        // Violet shards behind the armor.
        for _ in 0..<103 {
            let x = 264 + random() * 508, y = 91 + random() * 118
            let d = random() * 57
            c.move(to: .init(x: x, y: y))
            c.addLine(to: .init(x: x + d * (x > 477 ? 0.5 : -0.62), y: y - d))
            c.addLine(to: .init(x: x + 5, y: y + 17))
            c.setFillColor(color(random() > 0.5 ? 0x100D2C : 0xC68DFF, 0.1 + random() * 0.26))
            c.fillPath()
        }
        knight(c, center: .init(x: 481, y: 98), size: 181)
        gradient(c, colors: [color(0x110F2B, 0), color(0x100E25, 0.93)],
                 from: .init(x: 0, y: 132), to: .init(x: 0, y: 205))
        for _ in 0..<37 {
            let x = 269 + random() * 445, y = 40 + random() * 140
            let d = random() * 6
            c.setLineWidth(random() * 1.5)
            c.setStrokeColor(color(0xFF688C, 0.8))
            c.move(to: .init(x: x, y: y))
            c.addLine(to: .init(x: x+1.8*d, y: y-d))
            c.strokePath()
        }
    }
}
