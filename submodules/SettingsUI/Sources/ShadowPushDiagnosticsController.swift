import Foundation
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext

private enum ShadowMiscSection: Int32 {
    case gestures
    case channel
    case tools
}

private enum ShadowMiscEntry: ItemListNodeEntry {
    case disableStoryCameraSwipe(Bool)
    case cameraSwipeFooter
    case betaChannel(Bool)
    case betaChannelFooter
    case pushDiagnostics

    var section: ItemListSectionId {
        switch self {
        case .disableStoryCameraSwipe, .cameraSwipeFooter:
            return ShadowMiscSection.gestures.rawValue
        case .betaChannel, .betaChannelFooter:
            return ShadowMiscSection.channel.rawValue
        case .pushDiagnostics:
            return ShadowMiscSection.tools.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .disableStoryCameraSwipe: return 0
        case .cameraSwipeFooter: return 1
        case .betaChannel: return 2
        case .betaChannelFooter: return 3
        case .pushDiagnostics: return 4
        }
    }

    static func < (lhs: ShadowMiscEntry, rhs: ShadowMiscEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! ShadowMiscArguments
        switch self {
        case let .disableStoryCameraSwipe(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Отключить свайп к камере", value: value, sectionId: self.section, style: .blocks, updated: arguments.updateDisableStoryCameraSwipe)
        case .cameraSwipeFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Отключает только жест, который открывает камеру истории из списка чатов. Кнопки камеры и создание историй продолжат работать."), sectionId: self.section)
        case let .betaChannel(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Бета-версии", value: value, sectionId: self.section, style: .blocks, updated: arguments.updateBetaChannel)
        case .betaChannelFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Проверка обновлений предложит бета-сборку, если она новее. Бета может работать нестабильно."), sectionId: self.section)
        case .pushDiagnostics:
            return ItemListDisclosureItem(presentationData: presentationData, title: "Диагностика push", label: "", sectionId: self.section, style: .blocks, action: arguments.openPushDiagnostics)
        }
    }
}

private final class ShadowMiscArguments {
    let updateDisableStoryCameraSwipe: (Bool) -> Void
    let updateBetaChannel: (Bool) -> Void
    let openPushDiagnostics: () -> Void

    init(updateDisableStoryCameraSwipe: @escaping (Bool) -> Void, updateBetaChannel: @escaping (Bool) -> Void, openPushDiagnostics: @escaping () -> Void) {
        self.updateDisableStoryCameraSwipe = updateDisableStoryCameraSwipe
        self.updateBetaChannel = updateBetaChannel
        self.openPushDiagnostics = openPushDiagnostics
    }
}

public func shadowMiscController(context: AccountContext) -> ViewController {
    return shadowMiscController(context: context, focus: nil)
}

func shadowMiscController(context: AccountContext, focus: ShadowSettingsSearchItem?) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    let linkRows = ShadowSettingsLinkRows()
    var focusedIndex: Int?
    let arguments = ShadowMiscArguments(updateDisableStoryCameraSwipe: { value in
        let _ = updateAyuGramSettings(postbox: context.account.postbox, { settings in
            var settings = settings
            settings.disableStoryCameraSwipe = value
            return settings
        }).startStandalone()
    }, updateBetaChannel: { value in
        let _ = updateAyuGramSettings(postbox: context.account.postbox, { settings in
            var settings = settings
            settings.updateChannelBeta = value
            return settings
        }).startStandalone()
    }, openPushDiagnostics: {
        pushControllerImpl?(shadowPushDiagnosticsController(context: context))
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, ayuGramSettings(postbox: context.account.postbox))
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let entries: [ShadowMiscEntry] = [
            .disableStoryCameraSwipe(settings.disableStoryCameraSwipe),
            .cameraSwipeFooter,
            .betaChannel(settings.updateChannelBeta),
            .betaChannelFooter,
            .pushDiagnostics
        ]
        linkRows.stableIds = entries.map { $0.stableId }
        focusedIndex = shadowSettingsFocusIndex(stableIds: entries.map { $0.stableId }, target: focus)
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Разное"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    shadowSettingsInstallLinkMenu(controller: controller, context: context, screen: "misc", rows: linkRows)
    if focus != nil {
        shadowSettingsInstallFocus(controller: controller, index: { focusedIndex }, color: shadowSettingsPulseColor(context.sharedContext.currentPresentationData.with { $0 }.theme))
    }
    pushControllerImpl = { [weak controller] value in
        (controller?.navigationController as? NavigationController)?.pushViewController(value)
    }
    return controller
}

private enum ShadowPushEntry: ItemListNodeEntry {
    case relayServer(String)
    case relaySave
    case relayFooter(String)
    case report(String)
    case token(String)
    case retry
    case help

    var section: ItemListSectionId {
        switch self {
        case .relayServer, .relaySave, .relayFooter: return 0
        case .report: return 1
        case .token: return 2
        case .retry: return 3
        case .help: return 4
        }
    }
    var stableId: Int32 {
        switch self {
        case .relayServer: return 0
        case .relaySave: return 1
        case .relayFooter: return 2
        case .report: return 3
        case .token: return 4
        case .retry: return 5
        case .help: return 6
        }
    }
    static func < (lhs: ShadowPushEntry, rhs: ShadowPushEntry) -> Bool { return lhs.stableId < rhs.stableId }
    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! ShadowPushArguments
        switch self {
        case let .relayServer(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(), text: text, placeholder: "https://push.example.com", type: .regular(capitalization: false, autocorrection: false), returnKeyType: .done, clearType: .onFocus, sectionId: self.section, textUpdated: arguments.updateRelayServer, action: arguments.saveRelayServer)
        case .relaySave:
            return ItemListActionItem(presentationData: presentationData, title: "Сохранить адрес сервера", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: arguments.saveRelayServer)
        case let .relayFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .report(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .token(text):
            return ItemListDisclosureItem(presentationData: presentationData, title: "APNs device token", label: text, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, action: arguments.toggleToken)
        case .retry:
            return ItemListActionItem(presentationData: presentationData, title: "Повторить регистрацию push", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: arguments.retry)
        case .help:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Токен скрыт: нажмите на строку, чтобы показать/скрыть его локально. Не публикуйте скриншоты с токеном.\n\nСтатусы относятся к этой сессии приложения и выбранному аккаунту. APNs callback и Telegram Bool=true не доказывают доставку push. Ошибки APNs Provider API доступны только серверу-отправителю. Повторная регистрация не запрашивает разрешение на показ уведомлений — его можно изменить в настройках iOS.\n\nEntitlements прочитаны из XML-блока подписи исполняемого файла, не из профиля. Это не проверка подписи и не запрос к ядру; для DER-only подписи значение будет неизвестно. NSE detected означает наличие расширения, а не его успешный запуск."), sectionId: self.section)
        }
    }
}

private final class ShadowPushArguments {
    let toggleToken: () -> Void
    let retry: () -> Void
    let updateRelayServer: (String) -> Void
    let saveRelayServer: () -> Void
    init(toggleToken: @escaping () -> Void, retry: @escaping () -> Void, updateRelayServer: @escaping (String) -> Void, saveRelayServer: @escaping () -> Void) {
        self.toggleToken = toggleToken
        self.retry = retry
        self.updateRelayServer = updateRelayServer
        self.saveRelayServer = saveRelayServer
    }
}

public func shadowPushDiagnosticsController(context: AccountContext) -> ViewController {
    let revealed = ValuePromise<Bool>(false, ignoreRepeated: true)
    var isRevealed = false
    let permission = ValuePromise<String>("Запрос состояния iOS…", ignoreRepeated: true)
    let refreshPermission: () -> Void = {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            permission.set("\(settings.authorizationStatus) (raw=\(settings.authorizationStatus.rawValue)), alert=\(settings.alertSetting.rawValue), sound=\(settings.soundSetting.rawValue), badge=\(settings.badgeSetting.rawValue)")
        }
    }
    var relayDraft = ShadowPushRelaySettings.serverUrl ?? ""
    let relayError = ValuePromise<String?>(nil, ignoreRepeated: true)
    let arguments = ShadowPushArguments(toggleToken: {
        isRevealed.toggle()
        revealed.set(isRevealed)
    }, retry: {
        refreshPermission()
        ShadowPushDiagnostics.shared.apnsRegistrationCalled()
        UIApplication.shared.registerForRemoteNotifications()
        context.sharedContext.updateNotificationTokensRegistration()
    }, updateRelayServer: { text in
        relayDraft = text
        relayError.set(nil)
    }, saveRelayServer: {
        if ShadowPushRelaySettings.setServerUrl(relayDraft) {
            relayDraft = ShadowPushRelaySettings.serverUrl ?? ""
            relayError.set(nil)
        } else {
            relayError.set("Адрес не сохранён: нужен адрес вида https://домен, без пробелов.")
        }
    })
    let bundleId = Bundle.main.bundleIdentifier ?? "unknown"
    let entitlements = ShadowCodeSignature.entitlements(executableURL: Bundle.main.executableURL)
    func value(_ key: String) -> String {
        guard let entitlements = entitlements else { return "Не удалось прочитать подпись" }
        guard let value = entitlements[key] else { return "Отсутствует" }
        if let values = value as? [String] { return values.joined(separator: ", ") }
        return String(describing: value)
    }
    let appGroup = "group.\(bundleId)"
    let groupAccessible = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    let pluginURLs = Bundle.main.builtInPlugInsURL.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
    let services = pluginURLs.compactMap { url -> String? in
        guard let bundle = Bundle(url: url), let ext = bundle.infoDictionary?["NSExtension"] as? [String: Any], ext["NSExtensionPointIdentifier"] as? String == "com.apple.usernotifications.service" else { return nil }
        let identifier = bundle.bundleIdentifier ?? url.lastPathComponent
        let signed = ShadowCodeSignature.entitlements(executableURL: bundle.executableURL)
        let teamKey = "com.apple.developer.team-identifier"
        let groupKey = "com.apple.security.application-groups"
        guard let team = entitlements?[teamKey] as? String,
              let extensionTeam = signed?[teamKey] as? String else {
            return identifier + " · подпись не прочитана"
        }
        let matches = identifier == bundleId + ".NotificationService"
            && extensionTeam == team
            && signed?["application-identifier"] as? String == team + "." + identifier
            && entitlements?["application-identifier"] as? String == team + "." + bundleId
            && (signed?[groupKey] as? [String])?.contains(appGroup) == true
            && (entitlements?[groupKey] as? [String])?.contains(appGroup) == true
            && ["development", "production"].contains(value("aps-environment"))
            && groupAccessible
        let status = matches ? "App ID, команда и группа совпадают" : "проверьте App ID, команду, APNs и группу"
        return "\(identifier) · \(extensionTeam) · \(status)"
    }
    let staticReport = """
    CFBundleIdentifier: \(bundleId)
    application-identifier: \(value("application-identifier"))
    Team Identifier: \(value("com.apple.developer.team-identifier"))
    aps-environment: \(value("aps-environment"))
    Communication Notifications: \(value("com.apple.developer.usernotifications.communication"))
    keychain-access-groups: \(value("keychain-access-groups"))
    application-groups: \(value("com.apple.security.application-groups"))
    Build: \(ShadowPushDiagnostics.telegramSandbox ? "DEBUG" : "release")
    Telegram appSandbox: \(ShadowPushDiagnostics.telegramSandbox)
    APNs relay: \(ShadowPushRelaySettings.apnsSandbox ? "Sandbox" : "Production")
    Expected App Group: \(appGroup)
    Shared container accessible: \(groupAccessible)
    NotificationService detected: \(services.isEmpty ? "Нет" : services.joined(separator: ", "))
    """
    let ticks = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let timer = SwiftSignalKit.Timer(timeout: 2.0, repeat: true, completion: {
            refreshPermission()
            subscriber.putNext(0)
        }, queue: .mainQueue())
        timer.start()
        return ActionDisposable { timer.invalidate() }
    }
    refreshPermission()
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, permission.get(), revealed.get(), ticks, ShadowPushRelaySettings.serverUrlSignal(), relayError.get())
    |> map { presentationData, permission, revealed, _, relayServerUrl, relayError -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let snapshot = ShadowPushDiagnostics.shared.snapshot(accountId: context.account.id.int64)
        let voip = ShadowPushDiagnostics.shared.snapshot(accountId: context.account.id.int64, tokenType: 9)
        let webPush = ShadowPushDiagnostics.shared.snapshot(accountId: context.account.id.int64, tokenType: ShadowWebPush.tokenType)
        let relayFooter: String
        if let relayError {
            relayFooter = relayError
        } else if relayServerUrl == nil {
            relayFooter = "Сервер уведомлений не задан. Telegram не отправляет Shadow обычные push: без своего сервера уведомления не приходят."
        } else {
            relayFooter = "Web push: \(webPush.registration)\nОтвет Telegram подтверждает регистрацию только при Bool=true. Доставку проверьте входящим сообщением и по последнему событию NSE."
        }
        let lastNSE = groupAccessible ? UserDefaults(suiteName: appGroup)?.string(forKey: "ShadowPushNSELastEvent") : nil
        let report = """
        Notification permission: \(permission)
        iOS registeredForRemoteNotifications: \(UIApplication.shared.isRegisteredForRemoteNotifications)
        registerForRemoteNotifications called: \(snapshot.apnsCalled)
        APNs registration: \(snapshot.apnsStatus)

        \(staticReport)

        Telegram APNs: \(snapshot.registration)
        \(snapshot.parameters)
        Telegram VoIP: \(voip.registration)
        \(voip.parameters)
        Web push (свой сервер): \(webPush.registration)
        \(webPush.parameters)
        Последнее событие NSE на устройстве: \(lastNSE ?? "Не наблюдалось / нет общей группы")
        """
        let token: String
        if let data = snapshot.token {
            token = revealed ? data.map { String(format: "%02x", $0) }.joined() : "Получен (\(data.count) байт). Нажмите, чтобы показать."
        } else {
            token = "Не получен в этой сессии"
        }
        let entries: [ShadowPushEntry] = [.relayServer(relayDraft), .relaySave, .relayFooter(relayFooter), .report(report), .token(token), .retry, .help]
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Диагностика push"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false), arguments))
    }
    return ItemListController(context: context, state: signal)
}
