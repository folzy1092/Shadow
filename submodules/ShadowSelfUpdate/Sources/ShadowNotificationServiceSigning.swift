import Foundation

// Shadow: the rules for keeping the notification service extension in an
// auto-update. The extension decrypts pushes relayed through the owner's own
// server (tools/shadow-push-relay); without it iOS shows only the relay's
// fallback text. Only split releases need a second filename.
//
// Foundation only, so it is unit-tested by the Foundation suite.
public enum ShadowNotificationServiceSigning {
    public static let appexName = "NotificationService.appex"
    public static let legacyName = "NotificationServiceExtensionv1.appex"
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

    public static func updateProblem(profile: ShadowProvisioningProfile?, bundleId: String, installedTeam: String?, installedId: String?, now: Date = Date()) -> String? {
        guard let profile, !profile.isExpired(at: now) else {
            return "Выберите действующий профиль приложения."
        }
        guard let installedTeam, !installedTeam.isEmpty, installedTeam == profile.teamId,
              profile.covers(bundleId: bundleId), installedId == installedTeam + "." + bundleId else {
            return "Команда или App ID не совпадает с подписью Shadow. Для смены подписи установите отдельную копию и войдите заново. Сохраните старую копию."
        }
        return nil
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
        if profile.applicationIdentifier != profile.teamId + "." + extensionId {
            return "Профиль на \(profile.bundleIdPattern), а нужен на \(extensionId)."
        }
        if profile.isExpired(at: now) {
            return "Срок профиля истёк."
        }
        let group = appGroup(forApp: appBundleId)
        if let mainProfile {
            guard !mainProfile.isExpired(at: now), mainProfile.applicationIdentifier == mainProfile.teamId + "." + appBundleId,
                  ["development", "production"].contains(mainProfile.apsEnvironment ?? ""),
                  mainProfile.applicationGroups.contains(group) else {
                return "Проверьте срок, App ID, Push Notifications и группу \(group) в профиле приложения."
            }
            guard !Set(mainProfile.developerCertificates).isDisjoint(with: profile.developerCertificates) else {
                return "В профилях нет общего сертификата подписи."
            }
        }
        if !profile.applicationGroups.contains(group) {
            return "В профиле нет App Group \(group): включите App Groups у App ID \(extensionId), отметьте эту группу и скачайте профиль заново."
        }
        return nil
    }
}
