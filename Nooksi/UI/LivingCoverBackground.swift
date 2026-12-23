import AppKit
import CoreImage
import SwiftUI

/// A tiny, heavily blurred copy of the cover. Stretched to the island it gives
/// soft fields of its colours. Made once per title.
struct CoverBackdrop {
    let image: CGImage
    /// How much black is needed on top so white text always stays readable.
    let dimming: Double

    @MainActor private static let context = CIContext(options: [.cacheIntermediates: false])

    @MainActor static func make(from cover: NSImage) -> CoverBackdrop? {
        guard let source = cover.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side: CGFloat = 64
        let input = CIImage(cgImage: source)
        guard input.extent.width > 0, input.extent.height > 0 else { return nil }
        let small = input
            .transformed(by: .init(scaleX: side / input.extent.width, y: side / input.extent.height))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 7)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.45, kCIInputContrastKey: 1.04])
            .cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
        guard let image = context.createCGImage(small, from: small.extent) else { return nil }
        return .init(image: image, dimming: dimming(forLuminance: luminance(of: small)))
    }

    /// Bright covers are dimmed more than dark ones.
    static func dimming(forLuminance value: Double) -> Double { 0.34 + 0.34 * min(max(value, 0), 1) }

    @MainActor private static func luminance(of image: CIImage) -> Double {
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
    }
}

/// Fills the open island with the colours of the cover. The top stays black so
/// the island still reads as part of the screen edge.
struct LivingCoverBackground: View {
    let backdrop: CoverBackdrop
    let isMoving: Bool

    var body: some View {
        DriftingImage(backdrop: backdrop, isMoving: isMoving)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Core Animation moves the image in the window server, not in this app.
private struct DriftingImage: NSViewRepresentable {
    let backdrop: CoverBackdrop
    let isMoving: Bool

    func makeNSView(context: Context) -> DriftingImageView { DriftingImageView() }
    func updateNSView(_ view: DriftingImageView, context: Context) { view.update(backdrop, isMoving: isMoving) }
}

private final class DriftingImageView: NSView {
    private let layers = [CALayer(), CALayer()]
    private let dimming = CALayer()
    /// A gradient layer, because SwiftUI would draw it on the processor.
    private let fade = CAGradientLayer()
    private var isMoving = false
    private var image: CGImage?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for item in layers {
            item.contentsGravity = .resize
            item.magnificationFilter = .linear
            layer?.addSublayer(item)
        }
        layers[1].opacity = 0.5
        dimming.backgroundColor = .black
        layer?.addSublayer(dimming)
        fade.colors = [1, 0.55, 0].map { CGColor(gray: 0, alpha: $0) }
        fade.locations = [0, 0.22, 0.6]
        fade.startPoint = CGPoint(x: 0.5, y: 1)
        fade.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(fade)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ backdrop: CoverBackdrop, isMoving: Bool) {
        if image !== backdrop.image {
            image = backdrop.image
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layers.forEach { $0.contents = backdrop.image }
            dimming.opacity = Float(backdrop.dimming)
            CATransaction.commit()
        }
        guard isMoving != self.isMoving else { return }
        self.isMoving = isMoving
        applyAnimations()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimming.frame = bounds
        fade.frame = bounds
        // Large enough to cover every corner at any angle.
        let side = hypot(bounds.width, bounds.height) * 1.15
        for (index, item) in layers.enumerated() {
            item.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            item.position = CGPoint(x: bounds.midX, y: bounds.midY)
            if item.animation(forKey: "drift") == nil {
                item.transform = CATransform3DMakeRotation(index == 0 ? 0 : 2.4, 0, 0, 1)
            }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { applyAnimations() }
    }

    private func applyAnimations() {
        for (index, item) in layers.enumerated() {
            item.removeAnimation(forKey: "drift")
            guard isMoving else { continue }
            let start: Double = index == 0 ? 0 : 2.4
            let animation = CABasicAnimation(keyPath: "transform.rotation.z")
            animation.fromValue = start
            animation.toValue = start + (index == 0 ? 2 : -2) * Double.pi
            animation.duration = index == 0 ? 70 : 95
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // Slow colour fields need no more than a few frames per second.
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
            item.add(animation, forKey: "drift")
        }
    }
}
