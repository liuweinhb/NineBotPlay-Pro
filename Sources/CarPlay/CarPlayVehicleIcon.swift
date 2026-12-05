import ImageIO
import UIKit

enum CarPlayVehicleIcon {
    static let pixels = 120
    static let customKey = "carPlay.customVehicleIcon"
    static let labelKey = "carPlay.vehicleIconLabel"
    static let defaultLabel = "九号"

    static func normalizedLabel(_ value: String) -> String {
        let label = value.components(separatedBy: .controlCharacters)
            .joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return label.isEmpty ? defaultLabel : String(label.prefix(12))
    }

    // Original silhouette based on the upright stance and twin wheels of a Ninebot e-moped.
    static let preset: Data? = render { context, bounds in
        UIColor(red: 0.055, green: 0.09, blue: 0.12, alpha: 1).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: 24).fill()

        let ink = UIColor(red: 0.25, green: 0.97, blue: 0.77, alpha: 1)
        ink.setStroke()
        for center in [CGPoint(x: 33, y: 78), CGPoint(x: 88, y: 78)] {
            let tire = UIBezierPath(ovalIn: CGRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22))
            tire.lineWidth = 5
            tire.stroke()
        }
        ink.setFill()
        let body = UIBezierPath()
        body.move(to: CGPoint(x: 22, y: 65))
        body.addQuadCurve(to: CGPoint(x: 37, y: 54), controlPoint: CGPoint(x: 22, y: 56))
        body.addLine(to: CGPoint(x: 55, y: 54))
        body.addQuadCurve(to: CGPoint(x: 63, y: 60), controlPoint: CGPoint(x: 59, y: 54))
        body.addLine(to: CGPoint(x: 70, y: 67))
        body.addLine(to: CGPoint(x: 76, y: 49))
        body.addQuadCurve(to: CGPoint(x: 91, y: 59), controlPoint: CGPoint(x: 88, y: 45))
        body.addLine(to: CGPoint(x: 96, y: 67))
        body.addLine(to: CGPoint(x: 78, y: 67))
        body.addLine(to: CGPoint(x: 70, y: 81))
        body.addLine(to: CGPoint(x: 46, y: 81))
        body.addQuadCurve(to: CGPoint(x: 22, y: 65), controlPoint: CGPoint(x: 40, y: 63))
        body.fill()

        context.setStrokeColor(ink.cgColor)
        context.setLineWidth(5)
        context.setLineCap(.round)
        context.addLines(between: [CGPoint(x: 87, y: 79), CGPoint(x: 79, y: 40), CGPoint(x: 69, y: 38)])
        context.strokePath()
        UIColor.white.setFill()
        UIBezierPath(roundedRect: CGRect(x: 86, y: 55, width: 10, height: 4), cornerRadius: 2).fill()
    }

    static func icon(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 360
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: decoded)
        return render { context, bounds in
            let scale = max(bounds.width / image.size.width, bounds.height / image.size.height)
            let width = image.size.width * scale, height = image.size.height * scale
            UIBezierPath(roundedRect: bounds, cornerRadius: 24).addClip()
            UIColor.black.setFill()
            context.fill(bounds)
            image.draw(in: CGRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2,
                                  width: width, height: height))
        }
    }

    static func validated(_ png: Data?) -> Data? {
        guard let png, !png.isEmpty, png.count <= 96_000,
              png.prefix(8) == Data([137, 80, 78, 71, 13, 10, 26, 10]), png.count >= 24,
              png.be32(16) == UInt32(pixels), png.be32(20) == UInt32(pixels) else { return nil }
        return png
    }

    private static func render(_ drawing: (CGContext, CGRect) -> Void) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        return UIGraphicsImageRenderer(bounds: bounds, format: format)
            .pngData { drawing($0.cgContext, bounds) }
    }
}
