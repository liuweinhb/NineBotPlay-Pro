import SwiftUI
import AVFoundation

/// A one-frame mailbox. The phone reads it at display refresh; BLE reads only
/// when its own transmitter is ready. Neither can backlog the other.
final class CarPlayFrameStore: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: CGImage?

    func publish(_ image: CGImage?) { lock.withLock { frame = image } }
    func latest() -> CGImage? { lock.withLock { frame } }
}

struct CarPlayPhonePreview: UIViewRepresentable {
    let frames: CarPlayFrameStore
    let reservedTop: Int
    var onTouch: ((Double, Double, Bool) -> Void)?

    func makeUIView(context: Context) -> VideoView { VideoView() }
    func updateUIView(_ view: VideoView, context: Context) {
        view.frames = frames
        view.reservedTop = reservedTop
        view.onTouch = onTouch
        view.isUserInteractionEnabled = onTouch != nil
        view.setNeedsLayout()
    }

    final class VideoView: UIView {
        var frames: CarPlayFrameStore?
        var reservedTop = SmallDisplay.defaultReservedTop
        var onTouch: ((Double, Double, Bool) -> Void)?
        private let content = CALayer()
        private var displayed: CGImage?
        private var link: CADisplayLink?
        private var contact: CGPoint?

        init() {
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            content.contentsGravity = .resizeAspect
            content.magnificationFilter = .linear
            layer.addSublayer(content)
            isAccessibilityElement = true
            accessibilityLabel = "CarPlay 手机预览"
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:)") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            link = nil
            guard window != nil else { return }
            let displayLink = CADisplayLink(target: self, selector: #selector(redraw))
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            displayLink.add(to: .main, forMode: .common)
            link = displayLink
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let top = bounds.height * CGFloat(reservedTop) / CGFloat(SmallDisplay.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            content.frame = CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
            CATransaction.commit()
        }

        @objc private func redraw() {
            let latest = frames?.latest()
            guard latest !== displayed else { return }
            displayed = latest
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            content.contents = latest
            CATransaction.commit()
        }

        private func point(_ touch: UITouch, clamped: Bool) -> CGPoint? {
            guard let displayed else { return nil }
            let frame = AVMakeRect(aspectRatio: CGSize(width: displayed.width, height: displayed.height), insideRect: content.frame)
            guard frame.width > 0, frame.height > 0 else { return nil }
            let point = touch.location(in: self)
            guard clamped || frame.contains(point) else { return nil }
            return CGPoint(x: min(1, max(0, (point.x - frame.minX) / frame.width)),
                           y: min(1, max(0, (point.y - frame.minY) / frame.height)))
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first, let point = point(touch, clamped: false) else { return }
            contact = point
            onTouch?(point.x, point.y, true)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard contact != nil, let touch = touches.first, let point = point(touch, clamped: true) else { return }
            contact = point
            onTouch?(point.x, point.y, true)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release() }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release() }

        private func release() {
            if let contact { onTouch?(contact.x, contact.y, false) }
            contact = nil
        }
    }
}
