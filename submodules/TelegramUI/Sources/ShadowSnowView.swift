import UIKit
import TelegramCore

final class ShadowSnowView: UIView {
    private var particles: [CALayer] = []
    private var renderedSize: CGSize = .zero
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
        if self.renderedSize != self.bounds.size {
            self.clearParticles()
            self.renderedSize = self.bounds.size
        }
        guard self.particles.count != specs.count else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while self.particles.count > specs.count {
            let particle = self.particles.removeLast()
            particle.removeFromSuperlayer()
        }
        for spec in specs.dropFirst(self.particles.count) {
            self.addParticle(spec)
        }
        CATransaction.commit()
    }

    private func addParticle(_ spec: ShadowSnowParticleSpec) {
        let size = CGFloat(spec.size)
        let x = CGFloat(spec.x) * self.bounds.width
        let startY = -size
        let endY = self.bounds.height + size
        let span = endY - startY
        let sway = CGFloat(spec.drift)
        let step = span / 6.0

        // Both cubics have the same tangent where they meet. The sprite repeats
        // only after it has left the bottom edge and before it enters the top.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: startY))
        path.addCurve(to: CGPoint(x: x, y: startY + span * 0.5),
                      control1: CGPoint(x: x + sway, y: startY + step),
                      control2: CGPoint(x: x + sway, y: startY + 2.0 * step))
        path.addCurve(to: CGPoint(x: x, y: endY),
                      control1: CGPoint(x: x - sway, y: endY - 2.0 * step),
                      control2: CGPoint(x: x - sway, y: endY - step))

        let particle = CALayer()
        particle.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        particle.contents = Self.snowflake.cgImage
        particle.contentsScale = Self.snowflake.scale
        particle.contentsGravity = .resizeAspect
        particle.opacity = Float(spec.opacity)
        particle.position = CGPoint(x: x, y: startY + span * CGFloat(spec.phase))
        let initialAngle = spec.phase * 2.0 * Double.pi
        particle.transform = CATransform3DMakeRotation(CGFloat(initialAngle), 0.0, 0.0, 1.0)
        self.layer.addSublayer(particle)
        self.particles.append(particle)

        let now = particle.convertTime(CACurrentMediaTime(), from: nil)
        let fall = CAKeyframeAnimation(keyPath: "position")
        fall.path = path
        fall.calculationMode = .paced
        fall.duration = Double(span) / spec.velocity
        fall.repeatCount = .infinity
        fall.beginTime = now - fall.duration * spec.phase
        particle.add(fall, forKey: "shadowSnowFall")

        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = initialAngle
        let turn = spec.angularVelocity < 0.0 ? -2.0 * Double.pi : 2.0 * Double.pi
        spin.toValue = initialAngle + turn
        spin.duration = abs(turn / spec.angularVelocity)
        spin.timingFunction = CAMediaTimingFunction(name: .linear)
        spin.repeatCount = .infinity
        spin.beginTime = now
        particle.add(spin, forKey: "shadowSnowSpin")
    }

    private static let snowflake = UIGraphicsImageRenderer(size: CGSize(width: 14.0, height: 14.0)).image { context in
        let canvas = context.cgContext
        canvas.translateBy(x: 7.0, y: 7.0)
        let path = CGMutablePath()
        for spoke in 0 ..< 6 {
            let rotation = CGAffineTransform(rotationAngle: CGFloat(spoke) * .pi / 3.0)
            path.move(to: .zero, transform: rotation)
            path.addLine(to: CGPoint(x: 0.0, y: 5.5), transform: rotation)
            path.move(to: CGPoint(x: -1.65, y: 4.65), transform: rotation)
            path.addLine(to: CGPoint(x: 0.0, y: 3.4), transform: rotation)
            path.addLine(to: CGPoint(x: 1.65, y: 4.65), transform: rotation)
        }

        // A diffuse shadow keeps the white sprite visible on light surfaces.
        canvas.setShadow(offset: .zero, blur: 1.25, color: UIColor(white: 0.18, alpha: 0.58).cgColor)
        canvas.setLineCap(.round)
        canvas.setLineJoin(.round)
        canvas.setStrokeColor(UIColor.white.cgColor)
        canvas.setLineWidth(1.45)
        canvas.addPath(path)
        canvas.strokePath()
    }
}
