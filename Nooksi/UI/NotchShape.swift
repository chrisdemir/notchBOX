import SwiftUI

/// The island outline. `.notch` hangs from the screen edge with concave
/// shoulders like the hardware notch; the other styles float just below it.
struct NotchShape: Shape {
    var radius: CGFloat
    var shoulderWidth: CGFloat
    var shoulderDepth: CGFloat
    let style: ArtificialShape

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(radius, .init(shoulderWidth, shoulderDepth)) }
        set {
            radius = newValue.first
            shoulderWidth = newValue.second.first
            shoulderDepth = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0, rect.height > 0 else { return Path() }
        if style != .notch {
            let inset = rect.insetBy(dx: 1, dy: min(2, rect.height * 0.1))
            let limit = min(inset.width, inset.height) / 2
            return Path(roundedRect: inset, cornerRadius: style == .pill ? min(limit, 34) : min(limit, radius), style: .continuous)
        }
        let shoulder = min(max(shoulderWidth, 0), rect.width * 0.18)
        let depth = min(max(shoulderDepth, 0), rect.height * 0.42)
        let left = rect.minX + shoulder
        let right = rect.maxX - shoulder
        // Longer, flatter corner curves read as a continuous Apple-style corner.
        let corner = min(radius * 1.25, max(0, rect.height - depth), (right - left) / 2)
        let pull = corner * 0.30

        var path = Path()
        path.move(to: .init(x: rect.minX, y: rect.minY))
        path.addLine(to: .init(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: .init(x: right, y: rect.minY + depth), control: .init(x: right, y: rect.minY))
        path.addLine(to: .init(x: right, y: rect.maxY - corner))
        path.addCurve(
            to: .init(x: right - corner, y: rect.maxY),
            control1: .init(x: right, y: rect.maxY - pull),
            control2: .init(x: right - pull, y: rect.maxY)
        )
        path.addLine(to: .init(x: left + corner, y: rect.maxY))
        path.addCurve(
            to: .init(x: left, y: rect.maxY - corner),
            control1: .init(x: left + pull, y: rect.maxY),
            control2: .init(x: left, y: rect.maxY - pull)
        )
        path.addLine(to: .init(x: left, y: rect.minY + depth))
        path.addQuadCurve(to: .init(x: rect.minX, y: rect.minY), control: .init(x: left, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
