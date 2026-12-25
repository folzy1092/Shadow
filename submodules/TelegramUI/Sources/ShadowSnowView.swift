import UIKit
import TelegramCore

final class ShadowSnowView: UIView {
    private var emitter: CAEmitterLayer?

    var intensity: ShadowSnowIntensity {
        didSet {
            if self.intensity != oldValue {
                self.updateEmitter()
            }
        }
    }

    init(frame: CGRect, intensity: ShadowSnowIntensity) {
        self.intensity = intensity
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.layer.zPosition = 1

        NotificationCenter.default.addObserver(self, selector: #selector(self.systemAnimationSettingsChanged(_:)), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.systemAnimationSettingsChanged(_:)), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        self.updateEmitter()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.updateEmitter()
    }

    @objc private func systemAnimationSettingsChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.updateEmitter()
        }
    }

    private func updateEmitter() {
        guard self.window != nil, !self.bounds.isEmpty,
              !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            self.emitter?.removeFromSuperlayer()
            self.emitter = nil
            return
        }

        let emitter = self.emitter ?? self.makeEmitter()
        let rate: Float
        switch self.intensity {
        case .light: rate = 0.55
        case .normal: rate = 1.0
        case .heavy: rate = 1.6
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter.frame = self.bounds
        emitter.emitterPosition = CGPoint(x: emitter.bounds.midX, y: -8.0)
        emitter.emitterSize = CGSize(width: emitter.bounds.width + 140.0, height: 0.0)
        emitter.birthRate = rate * Float(max(0.65, min(2.0, emitter.bounds.width / 390.0)))
        if self.emitter == nil {
            self.layer.addSublayer(emitter)
            self.emitter = emitter
        }
        CATransaction.commit()
    }

    private func makeEmitter() -> CAEmitterLayer {
        let cell = CAEmitterCell()
        cell.contents = Self.snowflake.cgImage
        cell.contentsScale = Self.snowflake.scale
        cell.birthRate = 4.0
        cell.lifetime = 42.0
        cell.velocity = 45.0
        cell.velocityRange = 14.0
        cell.emissionLongitude = .pi / 2.0
        cell.emissionRange = .pi / 10.0
        cell.xAcceleration = 0.24
        cell.yAcceleration = 0.65
        cell.spinRange = 0.65
        cell.scale = 0.65
        cell.scaleRange = 0.4
        cell.alphaRange = 0.16
        cell.color = UIColor.white.withAlphaComponent(0.63).cgColor

        let emitter = CAEmitterLayer()
        emitter.emitterShape = .line
        emitter.emitterCells = [cell]
        // Start the emitter ahead of its first visible frame so flakes reach the content immediately.
        emitter.beginTime = self.layer.convertTime(CACurrentMediaTime(), from: nil) - 8.0
        return emitter
    }

    private static let snowflake = UIGraphicsImageRenderer(size: CGSize(width: 14.0, height: 14.0)).image { context in
        let canvas = context.cgContext
        canvas.translateBy(x: 7.0, y: 7.0)
        let path = CGMutablePath()
        for spoke in 0 ..< 6 {
            let rotation = CGAffineTransform(rotationAngle: CGFloat(spoke) * .pi / 3.0)
            path.move(to: .zero, transform: rotation)
            path.addLine(to: CGPoint(x: 0.0, y: 5.7), transform: rotation)
            path.move(to: CGPoint(x: -1.5, y: 4.8), transform: rotation)
            path.addLine(to: CGPoint(x: 0.0, y: 3.4), transform: rotation)
            path.addLine(to: CGPoint(x: 1.5, y: 4.8), transform: rotation)
        }

        canvas.setLineCap(.round)
        canvas.setStrokeColor(UIColor.black.withAlphaComponent(0.30).cgColor)
        canvas.setLineWidth(2.4)
        canvas.addPath(path)
        canvas.strokePath()
        canvas.setStrokeColor(UIColor.white.cgColor)
        canvas.setLineWidth(1.15)
        canvas.addPath(path)
        canvas.strokePath()
    }
}
