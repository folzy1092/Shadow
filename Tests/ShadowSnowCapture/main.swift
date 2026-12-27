import UIKit
import TelegramCore

// Standalone visual harness. Uses the production snow view and model, no
// Telegram account, network, fake emitter, or app reinstall is involved.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    var snow: ShadowSnowView?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let defaults = UserDefaults.standard
        let mode = defaults.string(forKey: "mode") ?? "on"
        let light = defaults.bool(forKey: "light")
        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        let host = root.view!
        host.backgroundColor = UIColor(white: light ? 0.88 : 0.12, alpha: 1)
        let button = UIButton(type: .system)
        button.setTitle("Touch probe", for: .normal)
        button.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(button)
        NSLayoutConstraint.activate([button.centerXAnchor.constraint(equalTo: host.centerXAnchor), button.centerYAnchor.constraint(equalTo: host.centerYAnchor), button.widthAnchor.constraint(equalToConstant: 130), button.heightAnchor.constraint(equalToConstant: 50)])
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        window.layoutIfNeeded()
        if mode != "off" {
            let snow = ShadowSnowView(frame: host.bounds, intensity: mode == "changed" ? .light : .heavy, energySaving: mode == "energy")
            host.addSubview(snow)
            self.snow = snow
            if mode == "detached" { snow.removeFromSuperview() }
            if mode == "reattached" { snow.removeFromSuperview(); host.addSubview(snow) }
            if mode == "changed" { snow.intensity = .heavy }
            if mode == "energy-changed" { snow.energySaving = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let hit = window.hitTest(button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: window), with: nil)
            let touchOK = hit === button || (hit?.isDescendant(of: button) ?? false)
            let attached = self.snow?.superview === host
            let expected = mode != "off" && mode != "detached"
            let boundsOK = !expected || (self.snow?.bounds.size == host.bounds.size)
            let particles = self.snow?.layer.sublayers?.count ?? 0
            let manifest: [String: Any] = ["ok": touchOK && attached == expected && boundsOK, "touchOK": touchOK, "attached": attached, "boundsOK": boundsOK, "particles": particles, "reduceMotion": UIAccessibility.isReduceMotionEnabled]
            let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("manifest.json")
            if let data = try? JSONSerialization.data(withJSONObject: manifest) { try? data.write(to: path, options: .atomic) }
        }
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
