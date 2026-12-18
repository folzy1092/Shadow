import Foundation
import CoreGraphics

/// Portrait only. The counter's layout frame ends at the usable right edge (including any
/// reserved bottom corner), even when there is no selection. In camera review the camera
/// may share this row. Reserve actual touch targets, not just the visible counter circle.
public func shadowRoundVideoButtonFrame(counterFrame: CGRect, counterCircleFrame: CGRect, counterVisible: Bool, cameraFrame: CGRect?, edgeInset: CGFloat, buttonSize: CGFloat, spacing: CGFloat) -> CGRect {
    let right = counterVisible ? counterFrame.minX : counterFrame.maxX - edgeInset
    let centerY = counterFrame.minY + counterCircleFrame.midY
    var frame = CGRect(x: right - buttonSize, y: centerY - buttonSize / 2.0, width: buttonSize, height: buttonSize)
    if let cameraFrame, frame.intersects(cameraFrame.insetBy(dx: -spacing, dy: 0.0)) {
        frame.origin.x = cameraFrame.minX - spacing - buttonSize
    }
    return frame
}
