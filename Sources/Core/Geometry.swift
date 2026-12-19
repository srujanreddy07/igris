import CoreGraphics
import Foundation

// Adapted from Freefall's CommandBox and Mapping (MIT, see NOTICE).
enum Geometry {
    static func clamped(_ frame: CGRect, to visible: CGRect) -> CGRect {
        let w = min(frame.width, visible.width), h = min(frame.height, visible.height)
        let x = min(max(frame.minX, visible.minX), visible.maxX - w)
        let top = min(max(frame.maxY, visible.minY + h), visible.maxY)
        return CGRect(x: x, y: top - h, width: w, height: h)
    }

    static func visibleFrame(at pointer: CGPoint, screens: [(frame: CGRect, visible: CGRect)]) -> CGRect? {
        let on = screens.first { s in
            s.frame.minX <= pointer.x && pointer.x <= s.frame.maxX
                && s.frame.minY <= pointer.y && pointer.y <= s.frame.maxY
        }
        return (on ?? screens.first)?.visible
    }

    static func frameSize(_ bounds: CGSize, scale: Double) -> (width: Int, height: Int)? {
        guard bounds.width.isFinite, bounds.height.isFinite, scale.isFinite,
              bounds.width >= 8, bounds.height >= 8, max(bounds.width, bounds.height) <= 32_768,
              (0.5...8).contains(scale) else { return nil }
        let factor = min(scale, 2560 / max(bounds.width, bounds.height))
        return (max(1, Int((bounds.width * factor).rounded())), max(1, Int((bounds.height * factor).rounded())))
    }

    /// Convert bottom-left Vision boxes to top-left SwiftUI coordinates, with letterboxing.
    static func overlay(_ box: CGRect, image: CGSize, view: CGSize) -> CGRect {
        guard min(image.width, image.height, view.width, view.height) > 0 else { return .zero }
        let scale = min(view.width / image.width, view.height / image.height)
        let w = image.width * scale, h = image.height * scale
        return CGRect(x: (view.width - w) / 2 + box.minX * w, y: (view.height - h) / 2 + (1 - box.maxY) * h,
                      width: box.width * w, height: box.height * h)
    }
}
