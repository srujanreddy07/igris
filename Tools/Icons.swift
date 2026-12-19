import Foundation
import ImageIO

@main
enum Icons {
    static func main() throws {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for multiplier in [1, 2] {
                let suffix = multiplier == 1 ? "" : "@2x"
                let url = destination.appendingPathComponent("icon_\(base)x\(base)\(suffix).png")
                guard let image = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
                else { throw CocoaError(.fileWriteUnknown) }
                CGImageDestinationAddImage(image, Artwork.icon(base * multiplier), nil)
                guard CGImageDestinationFinalize(image) else { throw CocoaError(.fileWriteUnknown) }
            }
        }
    }
}
