"""Snow routes must keep a transparent visible, non-interactive scene overlay."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "submodules/TelegramUI/Sources/AppDelegate.swift"
VIEW = ROOT / "submodules/TelegramUI/Sources/ShadowSnowView.swift"
CORE = ROOT / "submodules/TelegramCore/Sources/AyuGram/ShadowSnowIntensity.swift"

class SnowVisibilityContracts(unittest.TestCase):
    def test_persistent_host_and_reconciliation(self):
        app = APP.read_text()
        block = app.split("private func reconcileShadowSnow()", 1)[1].split("func application(", 1)[0]
        self.assertIn("self.mainWindow?.hostView.containerView", block)
        self.assertIn("view.superview !== host", block)
        self.assertIn("host.addSubview(view)", block)
        self.assertIn("view.frame = host.bounds", block)
        self.assertIn("self.window?.makeKeyAndVisible()\n        self.reconcileShadowSnow()", app)
        self.assertIn("self.chatReadHold.didBecomeActive()\n        self.reconcileShadowSnow()", app)
        self.assertIn("self.shadowSnowDisposable.set(nil)\n            self.updateShadowSnow(appearance: nil)", app)

    def test_initial_visible_particles_and_no_interaction(self):
        view = VIEW.read_text()
        for term in ("self.isOpaque = false", "self.backgroundColor = .clear", "self.isUserInteractionEnabled = false", "self.accessibilityElementsHidden = true", "self.layer.addSublayer(particle)", "particle.position = CGPoint", "spec.phase", "fall.repeatCount = .infinity", "particle.removeAllAnimations()", "particle.removeFromSuperlayer()"):
            self.assertIn(term, view)
        self.assertNotIn("CAEmitterLayer()", view)
        self.assertIn("override func didMoveToWindow()", view)
        self.assertIn("override func layoutSubviews()", view)

    def test_power_reduces_and_motion_is_respected(self):
        app, view, model = APP.read_text(), VIEW.read_text(), CORE.read_text()
        self.assertIn("ShadowSnowAppearance.active(intensity: intensity, appActive: active, locked: locked, energySaving: energySaving)", app)
        self.assertIn("self.appearance.energySaving || ProcessInfo.processInfo.isLowPowerModeEnabled", view)
        self.assertIn("reduceMotion: UIAccessibility.isReduceMotionEnabled", view)
        self.assertIn("guard let intensity, appActive, !locked", model)
        self.assertIn("energySaving ? 0.33 : 1.0", model)
        self.assertIn("guard !reduceMotion", model)
        self.assertIn("SnowAppearanceTests.swift", (ROOT / 'build-system/ci/test_shadow_foundation.py').read_text())

if __name__ == '__main__':
    unittest.main()
