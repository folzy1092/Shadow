import UIKit
import TelegramCore

final class ShadowSnowView: UIView {
    private var particles: [CALayer] = []
    private var renderedSize: CGSize = .zero
    private var renderedCount = 0
    private var appearance: ShadowSnowAppearance

    var intensity: ShadowSnowIntensity {
        get { self.appearance.intensity }
        set { self.setAppearance(ShadowSnowAppearance(intensity: newValue, energySaving: self.energySaving)) }
    }

    var energySaving: Bool {
        get { self.appearance.energySaving }
        set { self.setAppearance(ShadowSnowAppearance(intensity: self.intensity, energySaving: newValue)) }
    }

    init(frame: CGRect, intensity: ShadowSnowIntensity, energySaving: Bool = false) {
        self.appearance = ShadowSnowAppearance(intensity: intensity, energySaving: energySaving)
        super.init(frame: frame)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Above the normal Telegram root and presentation views, below debug overlays.
        self.layer.zPosition = 900.0

        NotificationCenter.default.addObserver(self, selector: #selector(self.systemAnimationSettingsChanged(_:)), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.systemAnimationSettingsChanged(_:)), name: .NSProcessInfoPowerStateDidChange, object: nil)
    }

    required init?(coder: NSCoder) { return nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    func setAppearance(_ appearance: ShadowSnowAppearance) {
        guard self.appearance != appearance else { return }
        self.appearance = appearance
        self.updateParticles()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        self.updateParticles()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.updateParticles()
    }

    @objc private func systemAnimationSettingsChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateParticles() }
    }

    private func clearParticles() {
        for particle in self.particles {
            particle.removeAllAnimations()
            particle.removeFromSuperlayer()
        }
        self.particles.removeAll()
        self.renderedSize = .zero
        self.renderedCount = 0
    }

    private func updateParticles() {
        guard self.window != nil, !self.bounds.isEmpty else {
            self.clearParticles()
            return
        }
        let saving = self.appearance.energySaving || ProcessInfo.processInfo.isLowPowerModeEnabled
        let specs = ShadowSnowParticleSpec.make(width: Double(self.bounds.width), height: Double(self.bounds.height), intensity: self.appearance.intensity, energySaving: saving, reduceMotion: UIAccessibility.isReduceMotionEnabled)
        guard !specs.isEmpty else {
            self.clearParticles()
            return
        }
        guard self.renderedSize != self.bounds.size || self.renderedCount != specs.count else { return }
        self.clearParticles()
        self.renderedSize = self.bounds.size
        self.renderedCount = specs.count

        // Fixed, pre-seeded sprites avoid a blank first frame and do not depend on
        // an offscreen CAEmitter's warm-up. Core Animation moves the layers without
        // a per-frame CPU timer. Flakes wrap only outside the visible top/bottom.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for spec in specs {
            let particle = CALayer()
            let size = CGFloat(spec.size)
            let x = CGFloat(spec.x) * self.bounds.width
            let startY = -size
            let endY = self.bounds.height + size
            let span = endY - startY
            let duration = Double(span) / spec.velocity
            particle.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            particle.contents = Self.snowflake.cgImage
            particle.contentsScale = Self.snowflake.scale
            particle.contentsGravity = .resizeAspect
            particle.opacity = Float(spec.opacity)
            particle.position = CGPoint(x: x, y: startY + span * CGFloat(spec.phase))
            self.layer.addSublayer(particle)
            self.particles.append(particle)

            let fall = CABasicAnimation(keyPath: "position.y")
            fall.fromValue = startY
            fall.toValue = endY
            fall.duration = duration
            fall.repeatCount = .infinity
            fall.timingFunction = CAMediaTimingFunction(name: .linear)
            fall.beginTime = particle.convertTime(CACurrentMediaTime(), from: nil) - duration * spec.phase
            particle.add(fall, forKey: "shadowSnowFall")

            let sway = CABasicAnimation(keyPath: "position.x")
            sway.fromValue = x
            sway.toValue = x + CGFloat(spec.drift)
            sway.duration = duration * 0.5
            sway.autoreverses = true
            sway.repeatCount = .infinity
            sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sway.beginTime = fall.beginTime
            particle.add(sway, forKey: "shadowSnowSway")
        }
        CATransaction.commit()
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
