import CoreText
import Foundation

enum Sample {
    /// This artwork contains no OCR hints. The demo follows the real Vision path.
    static func boardingPass() -> CGImage {
        Artwork.canvas(1200, 720) { c in
            func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                       _ rgb: Int, bold: Bool = false) {
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.scaleBy(x: 1, y: -1)
                c.textMatrix = .identity
                c.textPosition = .zero
                let attrs: [NSAttributedString.Key: Any] = [
                    .init(kCTFontAttributeName as String): CTFontCreateWithName(
                        (bold ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium") as CFString, size, nil),
                    .init(kCTForegroundColorAttributeName as String): Artwork.color(rgb)
                ]
                CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs)), c)
                c.restoreGState()
            }
            c.setFillColor(Artwork.color(0xFAFCFF))
            c.fill(.init(x: 0, y: 0, width: 1200, height: 720))
            c.setFillColor(Artwork.color(0x39297D))
            c.fill(.init(x: 0, y: 0, width: 1200, height: 112))
            Artwork.paintEmblem(c, at: .init(x: 84, y: 56), width: 56)
            label("Igris Air", 135, 75, 51, 0xFFFFFF, bold: true)
            label("BOARDING PASS", 805, 70, 38, 0xD7E9FF, bold: true)
            label("JFK", 63, 288, 144, 0x142C54, bold: true)
            label("New York", 70, 349, 43, 0x426087)
            label("SFO", 857, 288, 144, 0x142C54, bold: true)
            label("San Francisco", 855, 349, 43, 0x426087)
            c.setLineWidth(4)
            c.setStrokeColor(Artwork.color(0xAFBED4))
            c.setLineDash(phase: 0, lengths: [10, 12])
            c.move(to: .init(x: 409, y: 274))
            c.addQuadCurve(to: .init(x: 785, y: 274), control: .init(x: 597, y: 150))
            c.strokePath()
            c.setLineDash(phase: 0, lengths: [])
            c.setFillColor(Artwork.color(0x326CD6))
            c.fillEllipse(in: .init(x: 590, y: 201, width: 22, height: 22))
            label("Flight IG 204", 475, 311, 40, 0x305991, bold: true)
            c.setFillColor(Artwork.color(0xDBE4F2))
            c.fill(.init(x: 65, y: 402, width: 1070, height: 3))
            label("Boarding  8:30 AM", 67, 521, 47, 0x152D52, bold: true)
            label("Gate  B12", 610, 521, 47, 0x152D52, bold: true)
            label("Seat  4A", 963, 521, 47, 0x152D52, bold: true)
            c.setFillColor(Artwork.color(0xE8F0FE))
            c.fill(.init(x: 0, y: 600, width: 1200, height: 120))
            label("Sample itinerary for demonstration only", 68, 676, 42, 0x3B5A83)
        }
    }
}
