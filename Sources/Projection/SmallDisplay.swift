import UIKit

enum SmallDisplay {
    static let width = 240
    static let height = 320
    static let defaultReservedTop = 34
    static let clearance = 34...64

    static func compose(_ image: UIImage, reservedTop: Int, fill: Bool, zoom: CGFloat = 1,
                        offset: CGSize = .zero, width: CGFloat = CGFloat(SmallDisplay.width)) -> UIImage {
        let scale = width / CGFloat(Self.width)
        let top = CGFloat(reservedTop) * scale
        let height = CGFloat(Self.height) * scale
        let content = CGRect(x: 0, y: top, width: width, height: height - top)
        let rect = imageRect(size: image.size, in: content, fill: fill, zoom: zoom, offset: offset)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.cgContext.clip(to: content)
            ctx.cgContext.interpolationQuality = .high
            image.draw(in: rect)
        }
    }

    private static func imageRect(size: CGSize, in content: CGRect, fill: Bool, zoom: CGFloat,
                                  offset: CGSize) -> CGRect {
        let ratios = (content.width / size.width, content.height / size.height)
        let scale = (fill ? max(ratios.0, ratios.1) : min(ratios.0, ratios.1)) * zoom
        let width = size.width * scale
        let height = size.height * scale
        func clamp(_ v: CGFloat, travel: CGFloat) -> CGFloat { min(travel, max(-travel, v)) }
        let dx = clamp(offset.width * content.width, travel: max(0, (width - content.width) / 2))
        let dy = clamp(offset.height * content.height, travel: max(0, (height - content.height) / 2))
        return CGRect(x: content.midX - width / 2 + dx, y: content.midY - height / 2 + dy, width: width, height: height)
    }
}
