import Foundation

// Shadow: the rules for keeping the notification service extension in an
// auto-update. The extension decrypts pushes relayed through the owner's own
// server (tools/shadow-push-relay); without it iOS shows only the relay's
// fallback text. CI publishes two IPAs per build: Shadow.ipa without PlugIns/
// (sideloading) and Shadow-push.ipa with the extension. Auto-update takes the
// push one when a profile for the extension was imported in «Автообновление»,
// and signs the extension with that profile.
//
// Foundation only, so it is unit-tested by the Foundation suite.
public enum ShadowNotificationServiceSigning {
    public static let appexName = "NotificationService.appex"
    public static let standardAssetName = "Shadow.ipa"
    public static let pushAssetName = "Shadow-push.ipa"

    // The extension's bundle id under an installed main bundle id.
    public static func bundleId(forApp appBundleId: String) -> String {
        return appBundleId + ".NotificationService"
    }

    // The group the app and the extension share: the extension derives it from
    // its own bundle id (NotificationService.swift, "group.\(baseAppBundleId)").
    public static func appGroup(forApp appBundleId: String) -> String {
        return "group." + appBundleId
    }

    // .../build-N/Shadow.ipa -> .../build-N/Shadow-push.ipa; nil for any other
    // link (the release JSON may name another file).
    public static func pushAssetURL(for ipaURL: URL) -> URL? {
        guard ipaURL.lastPathComponent == standardAssetName else {
            return nil
        }
        return ipaURL.deletingLastPathComponent().appendingPathComponent(pushAssetName)
    }

    // nil when the profile can sign the extension of the app installed as
    // appBundleId; otherwise what is wrong, for the settings screen.
    public static func problem(with profile: ShadowProvisioningProfile, appBundleId: String, mainProfile: ShadowProvisioningProfile?, now: Date = Date()) -> String? {
        let extensionId = bundleId(forApp: appBundleId)
        if let mainProfile, mainProfile.teamId != profile.teamId {
            return "Профиль другой команды (\(profile.teamId)), а профиль приложения — \(mainProfile.teamId)."
        }
        if profile.isWildcard {
            return "Нужен профиль на App ID \(extensionId), а не wildcard: wildcard не даёт App Groups."
        }
        if !profile.covers(bundleId: extensionId) {
            return "Профиль на \(profile.bundleIdPattern), а нужен на \(extensionId)."
        }
        if profile.isExpired(at: now) {
            return "Срок профиля истёк."
        }
        let group = appGroup(forApp: appBundleId)
        if !profile.applicationGroups.contains(group) {
            return "В профиле нет App Group \(group): включите App Groups у App ID \(extensionId), отметьте эту группу и скачайте профиль заново."
        }
        return nil
    }
}
