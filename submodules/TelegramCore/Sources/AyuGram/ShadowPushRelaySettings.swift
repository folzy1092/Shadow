import Foundation
import SwiftSignalKit

/// Shadow: «Сервер уведомлений» — the address of the user's own push relay
/// (`tools/shadow-push-relay`). One value per device for every account, so it
/// lives in UserDefaults rather than in a per-account `AyuGramSettings`, and is
/// not masked by the disguise: hiding Shadow must not unregister its pushes.
public enum ShadowPushRelaySettings {
    private static let defaultsKey = "shadow.pushRelayServerUrl"
    private static let value = ValuePromise<String?>(ShadowPushRelaySettings.storedServerUrl(), ignoreRepeated: true)

    /// The normalized server address, or nil when none is set.
    public static var serverUrl: String? {
        return self.storedServerUrl()
    }

    public static func serverUrlSignal() -> Signal<String?, NoError> {
        return self.value.get()
    }

    /// Stores `text` after normalizing it. An empty text clears the address.
    /// Returns false, and changes nothing, when `text` is not a valid address.
    @discardableResult
    public static func setServerUrl(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: self.defaultsKey)
            self.value.set(nil)
            return true
        }
        guard let normalized = ShadowWebPush.normalizedServerUrl(trimmed) else {
            return false
        }
        UserDefaults.standard.set(normalized, forKey: self.defaultsKey)
        self.value.set(normalized)
        return true
    }

    /// Whether this install's APNs tokens belong to the sandbox environment.
    /// Prefer the signed executable. Fall back to the embedded profile for a release
    /// IPA re-signed with a development profile gets sandbox tokens, and the
    /// relay must send them to the sandbox APNs host or Apple rejects them.
    /// No embedded profile (App Store, TestFlight, Mac) means production.
    public static let apnsSandbox: Bool = {
        if let signed = ShadowCodeSignature.entitlements(executableURL: Bundle.main.executableURL)?["aps-environment"] as? String {
            return signed == "development"
        }
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else {
            return false
        }
        return ShadowPushRelaySettings.profileUsesSandboxApns(data)
    }()

    /// Reads `Entitlements.aps-environment` from a provisioning profile: a CMS
    /// envelope around a plain XML plist, which is cut out and parsed directly.
    static func profileUsesSandboxApns(_ profile: Data) -> Bool {
        guard let start = profile.range(of: Data("<?xml".utf8)), let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound ..< profile.endIndex) else {
            return false
        }
        let plistData = profile.subdata(in: start.lowerBound ..< end.upperBound)
        guard let plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any], let entitlements = plist["Entitlements"] as? [String: Any], let environment = entitlements["aps-environment"] as? String else {
            return false
        }
        return environment == "development"
    }

    private static func storedServerUrl() -> String? {
        guard let stored = UserDefaults.standard.string(forKey: self.defaultsKey), !stored.isEmpty else {
            return nil
        }
        return ShadowWebPush.normalizedServerUrl(stored)
    }
}
