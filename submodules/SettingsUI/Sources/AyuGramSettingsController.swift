import Foundation
import UIKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import AlertUI
import ShadowSelfUpdate
import PromptUI

// Shadow fork settings.
//
// The entry point (`ayuGramSettingsController`) groups settings by purpose:
// privacy, archive/media, interface, accounts and service tools. Everything is
// in Russian and uses Telegram's stock settings components.

// The maximum-age steps for the saved-attachments auto-clean, in seconds
// (0 = never). Kept in one place so picker and label stay in sync.
private let attachmentAgeIntervals: [Int32] = [0, 86400, 259200, 604800, 1209600, 2592000, 7776000, 15552000, 31536000]

private func attachmentAgeLabel(_ value: Int32) -> String {
    switch value {
    case 86400:
        return "1 день"
    case 259200:
        return "3 дня"
    case 604800:
        return "7 дней"
    case 1209600:
        return "14 дней"
    case 2592000:
        return "30 дней"
    case 7776000:
        return "90 дней"
    case 15552000:
        return "180 дней"
    case 31536000:
        return "1 год"
    default:
        return "Никогда"
    }
}

// The maximum-size steps for the saved-attachments cache, in bytes (0 = ∞).
private let attachmentSizeLimits: [Int64] = [0, 314572800, 1073741824, 2147483648, 5368709120, 6442450944, 12884901888]

private func shadowBottomBarScrollLabel(_ mode: Int32) -> String {
    switch mode {
    case 1: return "Скрывать при прокрутке вниз"
    case 2: return "Скрывать и показывать при остановке"
    case 3: return "Скрывать при прокрутке вверх и вниз"
    default: return "Всегда показывать"
    }
}

private func attachmentSizeLabel(_ value: Int64) -> String {
    switch value {
    case 314572800:
        return "300 МБ"
    case 1073741824:
        return "1 ГБ"
    case 2147483648:
        return "2 ГБ"
    case 5368709120:
        return "5 ГБ"
    case 6442450944:
        return "6 ГБ"
    case 12884901888:
        return "12 ГБ"
    default:
        return "∞"
    }
}

// MARK: - Hub

// Shadow: the hub. "Обновление Shadow" on top (→ shadowUpdateController), the
// search field, then sections grouped by purpose. Кастомизация is split into
// five parts (ShadowCustomizationPart) that show slices of the same screen, so
// shadow://customization/… links and search focus keep working.

enum ShadowCustomizationPart: Int32, CaseIterable {
    case messages
    case chats
    case profiles
    case media
    case icons

    var title: String {
        switch self {
        case .messages: return "Сообщения"
        case .chats: return "Чаты и звонки"
        case .profiles: return "Профили"
        case .media: return "Медиа и камера"
        case .icons: return "Иконки"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .messages: return "bubble.left.fill"
        case .chats: return "list.bullet"
        case .profiles: return "person.crop.circle.fill"
        case .media: return "camera.fill"
        case .icons: return "square.grid.2x2.fill"
        }
    }

    fileprivate var color: UIColor {
        switch self {
        case .messages: return ShadowIconColor.blue
        case .chats: return ShadowIconColor.green
        case .profiles: return ShadowIconColor.pink
        case .media: return ShadowIconColor.purple
        case .icons: return ShadowIconColor.yellow
        }
    }
}

private enum AyuHubSection: Int32 {
    case update
    case search
    case privacy
    case appearance
    case tools
    case accounts
    case service
}

private enum AyuHubEntry: ItemListNodeEntry {
    case update(detail: String, badge: Bool)
    case query(String)
    case result(ShadowSettingsSearchItem)
    case noResults
    case privacyHeader
    case ghost(Bool)
    case spy
    case chatLocks
    case secondSpace
    case emergency
    case appearanceHeader
    case customization(ShadowCustomizationPart)
    case toolsHeader
    case messageScreenshot
    case filters
    case chatStats
    case quickReplies
    case misc
    case pushDiagnostics
    case accountsHeader
    case hiddenAccounts
    case settingsSync
    case backup
    case crashReports(Int)
    case deviceAccess

    var section: ItemListSectionId {
        switch self {
        case .update:
            return AyuHubSection.update.rawValue
        case .query:
            return AyuHubSection.search.rawValue
        case .result, .noResults:
            return AyuHubSection.search.rawValue
        case .privacyHeader, .ghost, .spy, .chatLocks, .secondSpace, .emergency:
            return AyuHubSection.privacy.rawValue
        case .appearanceHeader, .customization:
            return AyuHubSection.appearance.rawValue
        case .toolsHeader, .messageScreenshot, .filters, .chatStats, .quickReplies, .misc, .pushDiagnostics:
            return AyuHubSection.tools.rawValue
        case .accountsHeader, .hiddenAccounts, .settingsSync, .backup:
            return AyuHubSection.accounts.rawValue
        case .crashReports, .deviceAccess:
            return AyuHubSection.service.rawValue
        }
    }

    // In display order (the list diff expects it).
    var stableId: Int32 {
        switch self {
        case .update: return 0
        case .query: return 1
        case let .result(item): return 10_000 + item.id
        case .noResults: return 2
        case .privacyHeader: return 10
        case .ghost: return 11
        case .spy: return 12
        case .chatLocks: return 13
        case .secondSpace: return 14
        case .emergency: return 15
        case .appearanceHeader: return 20
        case let .customization(part): return 21 + part.rawValue
        case .toolsHeader: return 30
        case .messageScreenshot: return 31
        case .filters: return 32
        case .chatStats: return 33
        case .quickReplies: return 35
        case .misc: return 36
        case .pushDiagnostics: return 37
        case .accountsHeader: return 40
        case .hiddenAccounts: return 41
        case .settingsSync: return 42
        case .backup: return 43
        case .crashReports: return 50
        case .deviceAccess: return 51
        }
    }

    static func <(lhs: AyuHubEntry, rhs: AyuHubEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuHubArguments
        let row: (String, String, UIColor, String, @escaping () -> Void) -> ListViewItem = { title, symbol, color, label, action in
            return ItemListDisclosureItem(presentationData: presentationData, icon: shadowSymbolIcon(symbol, color: color), title: title, label: label, sectionId: self.section, style: .blocks, action: action)
        }
        switch self {
        case let .update(detail, badge):
            return ItemListDisclosureItem(presentationData: presentationData, icon: shadowSymbolIcon("arrow.down.circle.fill", color: ShadowIconColor.blue), title: "Обновление Shadow", titleBadge: badge ? "1" : nil, label: detail, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.openUpdate()
            })
        case let .query(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: ""), text: value, placeholder: "Поиск настроек Shadow", type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: self.section, textUpdated: arguments.updateQuery, action: {})
        case let .result(item):
            // Customization rows live in the hub parts: show the part in the path.
            let path = item.destination == .customization ? (shadowCustomizationPart(for: item).map { "Shadow → \($0.title)" } ?? item.path) : item.path
            return ItemListDisclosureItem(presentationData: presentationData, title: item.title, label: path + "\n" + item.description, labelStyle: .multilineDetailText, sectionId: self.section, style: .blocks, action: { arguments.openResult(item) })
        case .noResults:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Ничего не найдено. Попробуйте другое слово на русском или английском."), sectionId: self.section)
        case .privacyHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ПРИВАТНОСТЬ", sectionId: self.section)
        case let .ghost(enabled):
            return row("Призрак", "eye.slash.fill", ShadowIconColor.indigo, enabled ? "Вкл" : "Выкл", { arguments.openGhost() })
        case .spy:
            return row("Сохранение", "tray.full.fill", ShadowIconColor.orange, "", { arguments.openSpy() })
        case .chatLocks:
            return row("Замки чатов", "lock.fill", ShadowIconColor.gray, "", { arguments.openFeature(.chatLocks) })
        case .secondSpace:
            return row("Второе пространство", "square.split.2x1.fill", ShadowIconColor.teal, "", { arguments.openFeature(.secondSpace) })
        case .emergency:
            return row("Экстренная защита", "exclamationmark.shield.fill", ShadowIconColor.red, "", { arguments.openFeature(.emergency) })
        case .appearanceHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ВНЕШНИЙ ВИД", sectionId: self.section)
        case let .customization(part):
            return row(part.title, part.symbol, part.color, "", { arguments.openCustomization(part) })
        case .toolsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИНСТРУМЕНТЫ", sectionId: self.section)
        case .messageScreenshot:
            return row("Скриншоты сообщений", "camera.viewfinder", ShadowIconColor.mint, "", { arguments.openMessageScreenshot() })
        case .filters:
            return row("Фильтры", "line.3.horizontal.decrease.circle.fill", ShadowIconColor.orange, "", { arguments.openFilters() })
        case .chatStats:
            return row("Итоги чатов", "chart.bar.fill", ShadowIconColor.blue, "", { arguments.openFeature(.chatStats) })
        case .quickReplies:
            return row("Шаблоны ответов", "text.bubble.fill", ShadowIconColor.blue, "", { arguments.openFeature(.quickReplies) })
        case .misc:
            return row("Подмена профиля", "person.crop.rectangle.fill", ShadowIconColor.purple, "", { arguments.openMisc() })
        case .pushDiagnostics:
            return row("Разное", "ellipsis.circle.fill", ShadowIconColor.gray, "", { arguments.openPushDiagnostics() })
        case .accountsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "АККАУНТЫ И ДАННЫЕ", sectionId: self.section)
        case .hiddenAccounts:
            return row("Скрытие аккаунтов", "person.crop.circle.badge.minus", ShadowIconColor.gray, "", { arguments.openHiddenAccounts() })
        case .settingsSync:
            return row("Синхронизация аккаунтов", "arrow.triangle.2.circlepath", ShadowIconColor.green, "", { arguments.openSettingsSync() })
        case .backup:
            return row("Резервная копия настроек", "externaldrive.fill", ShadowIconColor.blue, "", { arguments.openBackup() })
        case let .crashReports(count):
            return row("Отчёты о вылетах", "exclamationmark.triangle.fill", ShadowIconColor.red, "\(count)", { arguments.openCrashReports() })
        case .deviceAccess:
            return row("Доступ устройств", "iphone", ShadowIconColor.gray, "", { arguments.openDeviceAccess() })
        }
    }
}

private final class AyuHubArguments {
    var updateQuery: (String) -> Void = { _ in }
    var openResult: (ShadowSettingsSearchItem) -> Void = { _ in }
    var openUpdate: () -> Void = {}
    var openCustomization: (ShadowCustomizationPart) -> Void = { _ in }
    var openSpy: () -> Void = {}
    var openGhost: () -> Void = {}
    var openMisc: () -> Void = {}
    var openBackup: () -> Void = {}
    var openFilters: () -> Void = {}
    var openHiddenAccounts: () -> Void = {}
    var openPushDiagnostics: () -> Void = {}
    var openMessageScreenshot: () -> Void = {}
    var openFeature: (ShadowSettingsSearchDestination) -> Void = { _ in }
    var openCrashReports: () -> Void = {}
    var openDeviceAccess: () -> Void = {}
    var openSettingsSync: () -> Void = {}
}

func shadowSettingsSearchDestinationController(context: AccountContext, item: ShadowSettingsSearchItem) -> ViewController {
    switch item.destination {
    case .customization: return ayuCustomizationController(context: context, focus: item)
    case .spy: return ayuSpyController(context: context, focus: item)
    case .ghost: return ayuGhostController(context: context, focus: item)
    case .misc: return ayuMiscController(context: context, focus: item)
    case .backup: return shadowSettingsBackupController(context: context, focus: item)
    case .autoUpdate: return shadowAutoUpdateController(context: context, focus: item)
    case .chatStats: return shadowChatStatsListController(context: context)
    case .filters: return shadowMessageFiltersController(context: context)
    case .pushDiagnostics:
        if item.entryId == 0 {
            return shadowPushDiagnosticsController(context: context)
        } else {
            return shadowMiscController(context: context)
        }
    case .quickReplies: return shadowQuickRepliesController(context: context, focus: item)
    case .chatLocks: return shadowChatLocksController(context: context, focus: item)
    case .secondSpace: return shadowSecondSpaceController(context: context, focus: item)
    case .emergency: return shadowEmergencyController(context: context, focus: item)
    }
}

// autoCheckUpdates (shadow://updates) now opens the update screen right away.
public func ayuGramSettingsController(context: AccountContext, autoCheckUpdates: Bool = false) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    let query = ValuePromise<String>("", ignoreRepeated: true)
    let arguments = AyuHubArguments()

    arguments.updateQuery = { query.set(String($0.prefix(256))) }
    arguments.openResult = { item in
        pushControllerImpl?(shadowSettingsSearchDestinationController(context: context, item: item))
    }
    arguments.openUpdate = {
        pushControllerImpl?(shadowUpdateController(context: context))
    }
    arguments.openCustomization = { part in
        pushControllerImpl?(ayuCustomizationController(context: context, part: part))
    }
    arguments.openSpy = {
        pushControllerImpl?(ayuSpyController(context: context))
    }
    arguments.openGhost = {
        pushControllerImpl?(ayuGhostController(context: context))
    }
    arguments.openMisc = {
        pushControllerImpl?(ayuMiscController(context: context))
    }
    arguments.openBackup = {
        pushControllerImpl?(shadowSettingsBackupController(context: context))
    }
    arguments.openFilters = {
        pushControllerImpl?(shadowMessageFiltersController(context: context))
    }
    arguments.openHiddenAccounts = {
        pushControllerImpl?(shadowHiddenAccountsController(context: context))
    }
    arguments.openPushDiagnostics = {
        pushControllerImpl?(shadowMiscController(context: context))
    }
    arguments.openMessageScreenshot = {
        pushControllerImpl?(shadowMessageScreenshotSettingsController(context: context))
    }
    arguments.openSettingsSync = {
        pushControllerImpl?(shadowSettingsSyncController(context: context))
    }
    arguments.openDeviceAccess = {
        pushControllerImpl?(shadowDeviceAccessController(context: context))
    }
    arguments.openFeature = { destination in
        switch destination {
        case .quickReplies:
            pushControllerImpl?(shadowQuickRepliesController(context: context))
        case .chatLocks:
            pushControllerImpl?(shadowChatLocksController(context: context))
        case .secondSpace:
            pushControllerImpl?(shadowSecondSpaceController(context: context))
        case .emergency:
            pushControllerImpl?(shadowEmergencyController(context: context))
        case .chatStats:
            pushControllerImpl?(shadowChatStatsListController(context: context))
        default:
            break
        }
    }

    // Shadow: bumped when crash reports are sent or deleted.
    let crashRevision = ValuePromise<Int>(0, ignoreRepeated: false)
    var crashRevisionValue = 0
    arguments.openCrashReports = {
        let reports = ShadowCrashReports.shared.reports()
        guard !reports.isEmpty else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: "Приложение падало \(reports.count) раз(а). Отправьте отчёты разработчику — в них нет переписки, только технические данные.", parseMarkdown: false),
                ActionSheetButtonItem(title: "Отправить в чат…", color: .accent, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .excludeDisabled], hasContactSelector: false, title: "Кому отправить"))
                    picker.peerSelected = { [weak picker] peer, _ in
                        picker?.dismiss()
                        shadowSendCrashReports(context: context, peerId: peer.id, reports: reports, completion: {
                            crashRevisionValue += 1
                            crashRevision.set(crashRevisionValue)
                        })
                    }
                    pushControllerImpl?(picker)
                }),
                ActionSheetButtonItem(title: "Удалить отчёты", color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    ShadowCrashReports.shared.removeAll()
                    crashRevisionValue += 1
                    crashRevision.set(crashRevisionValue)
                })
            ]),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })])
        ])
        presentControllerImpl?(actionSheet, nil)
    }

    // The update row: checked quietly when the hub opens (two small requests
    // to raw.githubusercontent.com); the CI status is read only on the update
    // screen (GitHub API limit).
    let updateStatus = ValuePromise<ShadowUpdateCheck.Status?>(nil, ignoreRepeated: true)
    ShadowUpdateCheck.check(betaEnabled: currentAyuGramSettings(accountId: context.account.id).updateChannelBeta) { status in
        updateStatus.set(status)
    }

    // Shadow: the device whitelist editor is for the admins only.
    let isAdmin = ShadowDeviceAccess.hasAdminAccess(peerId: context.account.peerId.id._internalGetInt64Value())

    let settingsSignal: Signal<AyuGramSettings, NoError> = ayuGramSettings(postbox: context.account.postbox)
    let updateSignal: Signal<(ShadowUpdateCheck.Status?, ShadowSelfUpdater.State), NoError> = combineLatest(updateStatus.get(), ShadowSelfUpdater.shared.state)
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, query.get(), crashRevision.get(), settingsSignal, updateSignal)
    |> map { presentationData, query, _, settings, update -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let (status, selfUpdateState) = update
        let installed = ShadowUpdateCheck.installedBuild.map { "\($0)" } ?? "?"
        var detail = "\(ShadowVersion.fork) · сборка \(installed)"
        var badge = false
        if let running = shadowSelfUpdateShortText(selfUpdateState) {
            detail = running
        } else if let status {
            switch status {
            case let .available(release):
                let target = shadowForkVersion(release.changelog.first(where: { $0.build == release.build })?.version) ?? "\(release.build)"
                let summary = ShadowReleaseSummary(release).shortText
                detail = "Доступна \(target)" + (summary.isEmpty ? "" : " · \(summary)")
                badge = true
            case .upToDate:
                detail = "Актуально · \(ShadowVersion.fork)"
            case .failed:
                break
            }
        }

        var entries: [AyuHubEntry] = [.update(detail: detail, badge: badge), .query(query)]
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entries += [.privacyHeader, .ghost(settings.ghostMode), .spy, .chatLocks, .secondSpace, .emergency]
            entries.append(.appearanceHeader)
            entries += ShadowCustomizationPart.allCases.map { .customization($0) }
            entries += [.toolsHeader, .messageScreenshot, .filters, .chatStats, .quickReplies, .misc, .pushDiagnostics]
            entries += [.accountsHeader, .hiddenAccounts, .settingsSync, .backup]
            let crashCount = ShadowCrashReports.shared.reports().count
            if crashCount > 0 {
                entries.append(.crashReports(crashCount))
            }
            if isAdmin {
                entries.append(.deviceAccess)
            }
        } else {
            let matches = ShadowSettingsSearchIndex.search(query)
            entries += matches.isEmpty ? [.noResults] : matches.map { .result($0) }
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Shadow"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.view.endEditing(true)
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }
    if autoCheckUpdates {
        // After the hub is on screen, so "back" leads to it.
        Queue.mainQueue().after(0.3) {
            arguments.openUpdate()
        }
    }
    return controller
}

// MARK: - Accounts

private enum ShadowHiddenAccountsSection: Int32 {
    case accounts
    case info
}

private final class ShadowHiddenAccountsArguments {
    let updateHidden: (PeerId, Bool) -> Void

    init(updateHidden: @escaping (PeerId, Bool) -> Void) {
        self.updateHidden = updateHidden
    }
}

private enum ShadowHiddenAccountsEntry: ItemListNodeEntry {
    case account(Int32, PeerId, String, Bool, Bool)
    case info

    var section: ItemListSectionId {
        switch self {
        case .account:
            return ShadowHiddenAccountsSection.accounts.rawValue
        case .info:
            return ShadowHiddenAccountsSection.info.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case let .account(index, _, _, _, _):
            return index
        case .info:
            return 10_000
        }
    }

    static func <(lhs: ShadowHiddenAccountsEntry, rhs: ShadowHiddenAccountsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! ShadowHiddenAccountsArguments
        switch self {
        case let .account(_, peerId, title, isCurrent, isHidden):
            let suffix = isCurrent ? " · текущий" : ""
            let userId = peerId.id._internalGetInt64Value()
            return ItemListSwitchItem(presentationData: presentationData, title: "\(title) · ID \(userId)\(suffix)", value: isHidden, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHidden(peerId, value)
            })
        case .info:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Включённый переключатель скрывает аккаунт из списка и быстрого переключателя. Аккаунт не выходит из системы, продолжает синхронизацию и остаётся доступен на этом экране. Текущий аккаунт исчезнет из переключателя после перехода на другой."), sectionId: self.section)
        }
    }
}

private struct ShadowActiveAccount {
    let context: AccountContext
    let peer: EnginePeer
    let isCurrent: Bool
    let sortOrder: Int32
}

private func shadowActiveAccounts(context: AccountContext) -> Signal<[ShadowActiveAccount], NoError> {
    return context.sharedContext.activeAccountContexts
    |> mapToSignal { primary, accounts, _ -> Signal<[ShadowActiveAccount], NoError> in
        let primaryId = primary?.account.id
        let accountSignals: [Signal<ShadowActiveAccount?, NoError>] = accounts.map { _, accountContext, sortOrder in
            return accountContext.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: accountContext.account.peerId))
            |> map { peer -> ShadowActiveAccount? in
                guard let peer else {
                    return nil
                }
                return ShadowActiveAccount(
                    context: accountContext,
                    peer: peer,
                    isCurrent: accountContext.account.id == primaryId,
                    sortOrder: sortOrder
                )
            }
        }
        guard !accountSignals.isEmpty else {
            return .single([])
        }
        return combineLatest(accountSignals)
        |> map { values -> [ShadowActiveAccount] in
            return values.compactMap { $0 }.sorted { lhs, rhs in
                if lhs.isCurrent != rhs.isCurrent {
                    return lhs.isCurrent
                }
                return lhs.sortOrder < rhs.sortOrder
            }
        }
    }
}

public func shadowHiddenAccountsController(context: AccountContext) -> ViewController {
    let arguments = ShadowHiddenAccountsArguments(updateHidden: { peerId, value in
        ShadowHiddenAccounts.setHidden(value, peerId: peerId)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        shadowActiveAccounts(context: context),
        ShadowHiddenAccounts.signal()
    )
    |> deliverOnMainQueue
    |> map { presentationData, accounts, hiddenIds -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [ShadowHiddenAccountsEntry] = []
        var index: Int32 = 0
        for account in accounts {
            let peerId = account.context.account.peerId
            entries.append(.account(index, peerId, account.peer.compactDisplayTitle, account.isCurrent, hiddenIds.contains(peerId.toInt64())))
            index += 1
        }
        entries.append(.info)

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Скрытые аккаунты"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}

// MARK: - Синхронизация аккаунтов (ShadowSettingsSync)

private enum ShadowSettingsSyncSection: Int32 {
    case accounts
    case info
    case banners
}

private final class ShadowSettingsSyncArguments {
    let updateSynced: (Int64, Bool) -> Void
    var updateBanners: (Bool) -> Void = { _ in }

    init(updateSynced: @escaping (Int64, Bool) -> Void) {
        self.updateSynced = updateSynced
    }
}

private enum ShadowSettingsSyncEntry: ItemListNodeEntry {
    case header
    case account(Int32, Int64, String, Bool, Bool)
    case info
    case banners(Bool)
    case bannersFooter

    var section: ItemListSectionId {
        switch self {
        case .header, .account:
            return ShadowSettingsSyncSection.accounts.rawValue
        case .info:
            return ShadowSettingsSyncSection.info.rawValue
        case .banners, .bannersFooter:
            return ShadowSettingsSyncSection.banners.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .banners:
            return 20_000
        case .bannersFooter:
            return 20_001
        case .header:
            return -1
        case let .account(index, _, _, _, _):
            return index
        case .info:
            return 10_000
        }
    }

    static func <(lhs: ShadowSettingsSyncEntry, rhs: ShadowSettingsSyncEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! ShadowSettingsSyncArguments
        switch self {
        case .header:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "СИНХРОНИЗИРОВАТЬ НАСТРОЙКИ SHADOW", sectionId: self.section)
        case let .account(_, peerId, title, isCurrent, isSynced):
            let suffix = isCurrent ? " · текущий" : ""
            return ItemListCheckboxItem(presentationData: presentationData, title: "\(title)\(suffix)", style: .left, checked: isSynced, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.updateSynced(peerId, !isSynced)
            })
        case .info:
            return ItemListTextItem(presentationData: presentationData, text: .plain("У отмеченных аккаунтов все настройки Shadow одинаковые: изменение на одном сразу повторяется на остальных. При включении настройки текущего аккаунта копируются на все отмеченные — их прежние настройки заменятся. Работает только на этом устройстве."), sectionId: self.section)
        case let .banners(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Синхронизировать баннеры", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateBanners(value)
            })
        case .bannersFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Картинка над списком чатов и фон профиля/настроек тоже станут общими. Выключите, чтобы на аккаунтах были разные картинки."), sectionId: self.section)
        }
    }
}

func shadowSettingsSyncController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var latestAccounts: [ShadowActiveAccount] = []
    let currentPeerId = context.account.peerId.toInt64()

    let arguments = ShadowSettingsSyncArguments(updateSynced: { peerId, value in
        var ids = ShadowSettingsSync.ids()
        guard value else {
            ids.remove(peerId)
            ShadowSettingsSync.setIds(ids)
            return
        }
        // The current account's settings become the group's settings.
        var updatedIds = ids
        updatedIds.insert(peerId)
        updatedIds.insert(currentPeerId)
        let targets = latestAccounts.filter { account in
            let id = account.context.account.peerId.toInt64()
            return id != currentPeerId && updatedIds.contains(id)
        }
        let apply: () -> Void = {
            let _ = (shadowStoredAyuGramSettingsOnce(postbox: context.account.postbox)
            |> mapToSignal { source -> Signal<Never, NoError> in
                var writes: Signal<Never, NoError> = .complete()
                for target in targets {
                    writes = writes |> then(shadowApplySyncedAyuGramSettings(source, to: target.context.account.postbox))
                }
                return writes
            }
            |> deliverOnMainQueue).startStandalone(completed: {
                if ShadowSettingsSync.syncBanners {
                    let source = context.account.postbox.mediaBox.basePath
                    for target in targets {
                        AyuSavedMedia.copyBanners(fromBasePath: source, toBasePath: target.context.account.postbox.mediaBox.basePath)
                    }
                }
                ShadowSettingsSync.setIds(updatedIds)
            })
        }
        if targets.isEmpty {
            ShadowSettingsSync.setIds(updatedIds)
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let names = targets.map { $0.peer.compactDisplayTitle }.joined(separator: ", ")
        presentControllerImpl?(textAlertController(context: context, title: "Синхронизировать?", text: "Настройки Shadow на аккаунтах \(names) заменятся настройками текущего аккаунта. Дальше изменения будут общими.", actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: "Синхронизировать", action: {
                apply()
            })
        ]))
    })

    arguments.updateBanners = { value in
        ShadowSettingsSync.setSyncBanners(value)
        // Turning it on: the current account's images become everyone's.
        if value {
            let ids = ShadowSettingsSync.ids()
            let currentId = context.account.peerId.toInt64()
            guard ids.contains(currentId) else {
                return
            }
            let source = context.account.postbox.mediaBox.basePath
            for account in latestAccounts where ids.contains(account.context.account.peerId.toInt64()) {
                AyuSavedMedia.copyBanners(fromBasePath: source, toBasePath: account.context.account.postbox.mediaBox.basePath)
            }
        }
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        shadowActiveAccounts(context: context),
        ShadowSettingsSync.signal(),
        ShadowSettingsSync.syncBannersSignal()
    )
    |> deliverOnMainQueue
    |> map { presentationData, accounts, syncedIds, syncBanners -> (ItemListControllerState, (ItemListNodeState, Any)) in
        latestAccounts = accounts
        var entries: [ShadowSettingsSyncEntry] = [.header]
        var index: Int32 = 0
        for account in accounts {
            let peerId = account.context.account.peerId.toInt64()
            entries.append(.account(index, peerId, account.peer.compactDisplayTitle, account.isCurrent, syncedIds.contains(peerId)))
            index += 1
        }
        entries.append(.info)
        entries.append(.banners(syncBanners))
        entries.append(.bannersFooter)

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Синхронизация аккаунтов"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}

// A small shared helper for the sub-controllers.
private func ayuUpdateSettings(context: AccountContext, _ f: @escaping (AyuGramSettings) -> AyuGramSettings) {
    let _ = updateAyuGramSettings(postbox: context.account.postbox, { current in
        return f(current)
    }).start()
}

// MARK: - Кастомизация

private final class AyuCustomizationArguments {
    var openMessageScreenshot: () -> Void = {}
    var openHeaderButtons: () -> Void = {}
    var selectVoiceTimeFormat: () -> Void = {}
    var selectReplyTimecodeMode: () -> Void = {}
    var openChatVoiceSpeeds: () -> Void = {}
    var openChatBanners: () -> Void = {}
    var selectBusinessBotPinnedLayout: () -> Void = {}
    var openPaperclipActions: () -> Void = {}
    var openInputToolbarButtons: () -> Void = {}
    var openInputTranslateTemplates: () -> Void = {}
    var editPaperclipPrankSeconds: () -> Void = {}
    var editPaperclipPrankSendSeconds: () -> Void = {}
    var selectMediaSendQuality: () -> Void = {}
    var selectSnowIntensity: () -> Void = {}
    var updateSetting: (@escaping (inout AyuGramSettings) -> Void) -> Void = { _ in }
    // true: background color, false: glyph color.
    var pickSettingsIconColor: (Bool) -> Void = { _ in }
    var updatePreferUsernameForNonContacts: (Bool) -> Void = { _ in }
    var updatePreferUsernameForBots: (Bool) -> Void = { _ in }
    let updateShowMessageSeconds: (Bool) -> Void
    let updateEditedIndicatorAsPencil: (Bool) -> Void
    let updateEditedIndicatorText: (String) -> Void
    let updateDeletedIndicatorText: (String) -> Void
    let updateRegularEmojiFirst: (Bool) -> Void
    let updateDoubleTapToEdit: (Bool) -> Void
    let updateShowExactLastSeen: (Bool) -> Void
    let updateShowExactLastSeenSeconds: (Bool) -> Void
    let updateWideChannelPosts: (Bool) -> Void
    let updateShowExactViewCounts: (Bool) -> Void
    let updateShowForwardCount: (Bool) -> Void
    let updateRoundVideoBackCamera: (Bool) -> Void
    let updateCustomVideoMessageSpeed: (Bool) -> Void
    let updateShowCameraTile: (Bool) -> Void
    let updateCameraTileLivePreview: (Bool) -> Void
    let updateConfirmCalls: (Bool) -> Void
    let updateHideAllChatsFolder: (Bool) -> Void
    let updateFoldersAtBottom: (Bool) -> Void
    let updateHideBottomSearch: (Bool) -> Void
    let updateCompactBottomBar: (Bool) -> Void
    let selectBottomBarScrollMode: () -> Void
    let updateShowProfileId: (Bool) -> Void
    let updateShowProfileDC: (Bool) -> Void
    let updateShowRegistrationDate: (Bool) -> Void
    let updateHideOwnPhoneNumber: (Bool) -> Void
    let syncGitConfig: () -> Void
    let updateCustomBanner: (Bool) -> Void
    let chooseBanner: () -> Void
    let updateCustomProfileBackground: (Bool) -> Void
    let updateCustomProfileBackgroundForOthers: (Bool) -> Void
    let updateCustomProfileBackgroundForSettings: (Bool) -> Void
    let updateCustomProfileBackgroundFromAvatar: (Bool) -> Void
    let chooseProfileBackground: () -> Void

    init(
        updateShowMessageSeconds: @escaping (Bool) -> Void,
        updateEditedIndicatorAsPencil: @escaping (Bool) -> Void,
        updateEditedIndicatorText: @escaping (String) -> Void,
        updateDeletedIndicatorText: @escaping (String) -> Void,
        updateRegularEmojiFirst: @escaping (Bool) -> Void,
        updateDoubleTapToEdit: @escaping (Bool) -> Void,
        updateShowExactLastSeen: @escaping (Bool) -> Void,
        updateShowExactLastSeenSeconds: @escaping (Bool) -> Void,
        updateWideChannelPosts: @escaping (Bool) -> Void,
        updateShowExactViewCounts: @escaping (Bool) -> Void,
        updateShowForwardCount: @escaping (Bool) -> Void,
        updateRoundVideoBackCamera: @escaping (Bool) -> Void,
        updateCustomVideoMessageSpeed: @escaping (Bool) -> Void,
        updateShowCameraTile: @escaping (Bool) -> Void,
        updateCameraTileLivePreview: @escaping (Bool) -> Void,
        updateConfirmCalls: @escaping (Bool) -> Void,
        updateHideAllChatsFolder: @escaping (Bool) -> Void,
        updateFoldersAtBottom: @escaping (Bool) -> Void,
        updateHideBottomSearch: @escaping (Bool) -> Void,
        updateCompactBottomBar: @escaping (Bool) -> Void,
        selectBottomBarScrollMode: @escaping () -> Void,
        updateShowProfileId: @escaping (Bool) -> Void,
        updateShowProfileDC: @escaping (Bool) -> Void,
        updateShowRegistrationDate: @escaping (Bool) -> Void,
        updateHideOwnPhoneNumber: @escaping (Bool) -> Void,
        syncGitConfig: @escaping () -> Void,
        updateCustomBanner: @escaping (Bool) -> Void,
        chooseBanner: @escaping () -> Void,
        updateCustomProfileBackground: @escaping (Bool) -> Void,
        updateCustomProfileBackgroundForOthers: @escaping (Bool) -> Void,
        updateCustomProfileBackgroundForSettings: @escaping (Bool) -> Void,
        updateCustomProfileBackgroundFromAvatar: @escaping (Bool) -> Void,
        chooseProfileBackground: @escaping () -> Void
    ) {
        self.updateShowMessageSeconds = updateShowMessageSeconds
        self.updateEditedIndicatorAsPencil = updateEditedIndicatorAsPencil
        self.updateEditedIndicatorText = updateEditedIndicatorText
        self.updateDeletedIndicatorText = updateDeletedIndicatorText
        self.updateRegularEmojiFirst = updateRegularEmojiFirst
        self.updateDoubleTapToEdit = updateDoubleTapToEdit
        self.updateShowExactLastSeen = updateShowExactLastSeen
        self.updateShowExactLastSeenSeconds = updateShowExactLastSeenSeconds
        self.updateWideChannelPosts = updateWideChannelPosts
        self.updateShowExactViewCounts = updateShowExactViewCounts
        self.updateShowForwardCount = updateShowForwardCount
        self.updateRoundVideoBackCamera = updateRoundVideoBackCamera
        self.updateCustomVideoMessageSpeed = updateCustomVideoMessageSpeed
        self.updateShowCameraTile = updateShowCameraTile
        self.updateCameraTileLivePreview = updateCameraTileLivePreview
        self.updateConfirmCalls = updateConfirmCalls
        self.updateHideAllChatsFolder = updateHideAllChatsFolder
        self.updateFoldersAtBottom = updateFoldersAtBottom
        self.updateHideBottomSearch = updateHideBottomSearch
        self.updateCompactBottomBar = updateCompactBottomBar
        self.selectBottomBarScrollMode = selectBottomBarScrollMode
        self.updateShowProfileId = updateShowProfileId
        self.updateShowProfileDC = updateShowProfileDC
        self.updateShowRegistrationDate = updateShowRegistrationDate
        self.updateHideOwnPhoneNumber = updateHideOwnPhoneNumber
        self.syncGitConfig = syncGitConfig
        self.updateCustomBanner = updateCustomBanner
        self.chooseBanner = chooseBanner
        self.updateCustomProfileBackground = updateCustomProfileBackground
        self.updateCustomProfileBackgroundForOthers = updateCustomProfileBackgroundForOthers
        self.updateCustomProfileBackgroundForSettings = updateCustomProfileBackgroundForSettings
        self.updateCustomProfileBackgroundFromAvatar = updateCustomProfileBackgroundFromAvatar
        self.chooseProfileBackground = chooseProfileBackground
    }
}

private enum AyuCustomizationSection: Int32 {
    case buildInfo
    case appearance
    case chats
    case bottomBar
    case profiles
    case media
    case customRoundVideos
    case calls
    case githubConfig
    case banner
    case profileBackground
    case settingsIcons
    case businessBot
}

private enum AyuCustomizationEntry: ItemListNodeEntry {
    // Shadow: shown at the very top so a build can always be identified from
    // inside the app — this session's repeated "which build is this" confusion
    // (a compile error meant an earlier push never actually produced an
    // installable IPA, but there was no way to tell from the device alone)
    // is exactly what this is for. CFBundleVersion here is the exact commit-
    // count-based BUILD_NUMBER the CI workflow already stamps into the IPA
    // (same number the Telegram/Discord "Сборка готова" notification prints),
    // so no new build-system wiring is needed — just surfacing existing data.
    case buildInfo
    case appearanceHeader
    case messageScreenshot
    case headerButtons(String)
    case preferUsernameForNonContacts(Bool)
    case preferUsernameForBots(Bool)
    case showMessageSeconds(Bool)
    case editedIndicatorAsPencil(Bool)
    case editedIndicatorText(String)
    case deletedIndicatorText(String)
    case regularEmojiFirst(Bool)
    case doubleTapToEdit(Bool)
    case showExactLastSeen(Bool)
    case showExactLastSeenSeconds(Bool)
    case wideChannelPosts(Bool)
    case showExactViewCounts(Bool)
    case showForwardCount(Bool)
    case appearanceFooter

    case settingsIconsHeader
    case monochromeSettingsIcons(Bool)
    case settingsIconBackground(Int32)
    case settingsIconGlyph(Int32)
    case settingsIconsFooter

    case chatsHeader
    case hideAllChatsFolder(Bool)
    case hideStoriesBar(Bool)
    case chatSnow(Bool)
    case snowIntensity(ShadowSnowIntensity)
    case hideGiftButton(Bool)
    case hideGreetingSticker(Bool)
    case hidePremiumBadges(Bool)
    case hideSponsoredMessages(Bool)
    case unlimitedPinnedChats(Bool)
    case unlimitedFavorites(Bool)
    case localChatTranslation(Bool)
    case paperclipMenu(Bool)
    case paperclipActions(Int)
    case paperclipPrankImitation(Bool)
    case paperclipPrankSeconds(Int32)
    case paperclipPrankSendSeconds(Int32)
    case inputToolbar(Bool)
    case inputToolbarButtons(Int)
    case inputTranslateTemplates(Int)
    case compactChatList(Bool)
    case chatBanners(Bool)
    case chatBannersList(Int)
    case localVoiceTranscription(Bool)
    case voiceTimeFormat(Int32)
    case voiceTimeRoundVideos(Bool)
    case voiceTimeInPlayer(Bool)
    case replyTimecode(Bool)
    case replyTimecodeMode(Int32)
    case chatVoiceSpeed(Bool)
    case chatVoiceSpeedList(Int)
    case mediaSendQuality(Int32)
    case chatsFooter

    case businessBotHeader
    case businessBotPinned(Bool)
    case businessBotPinnedLayout(Int32)
    case businessBotPinnedFirst(Bool)
    case businessBotPinnedCompact(Bool)
    case businessBotFooter

    case bottomBarHeader
    case foldersAtBottom(Bool)
    case hideBottomSearch(Bool)
    case compactBottomBar(Bool)
    case bottomBarScrollMode(Int32)
    case bottomBarFooter

    case profilesHeader
    case showProfileId(Bool)
    case showProfileDC(Bool)
    case showRegistrationDate(Bool)
    case showChatStreak(Bool)
    case hideOwnPhoneNumber(Bool)
    case profilesFooter

    case mediaHeader
    case roundVideoBackCamera(Bool)
    case showCameraTile(Bool)
    case cameraTileLivePreview(Bool)
    case cameraTileCompact(Bool)
    case cameraTileNewCamera(Bool)
    case mediaUploadAccelerator(Bool)
    case mediaFooter

    case customRoundVideosHeader
    case customVideoMessageSpeed(Bool)
    case customRoundVideosFooter

    case callsHeader
    case confirmCalls(Bool)
    case callsFooter

    case githubConfigHeader
    case syncGithub
    case githubConfigFooter

    case bannerHeader
    case customBanner(Bool)
    case bannerChoose
    case bannerFooter

    case profileBackgroundHeader
    case customProfileBackground(Bool)
    case customProfileBackgroundForOthers(Bool)
    case customProfileBackgroundForSettings(Bool)
    case customProfileBackgroundFromAvatar(Bool)
    case profileBackgroundChoose
    case profileBackgroundFooter

    var section: ItemListSectionId {
        switch self {
        case .messageScreenshot: return AyuCustomizationSection.appearance.rawValue
        case .preferUsernameForNonContacts, .preferUsernameForBots: return AyuCustomizationSection.appearance.rawValue
        case .buildInfo:
            return AyuCustomizationSection.buildInfo.rawValue
        case .settingsIconsHeader, .monochromeSettingsIcons, .settingsIconBackground, .settingsIconGlyph, .settingsIconsFooter:
            return AyuCustomizationSection.settingsIcons.rawValue
        case .appearanceHeader, .showMessageSeconds, .editedIndicatorAsPencil, .editedIndicatorText, .deletedIndicatorText, .regularEmojiFirst, .doubleTapToEdit, .showExactLastSeen, .showExactLastSeenSeconds, .wideChannelPosts, .showExactViewCounts, .showForwardCount, .appearanceFooter:
            return AyuCustomizationSection.appearance.rawValue
        case .headerButtons: return AyuCustomizationSection.chats.rawValue
        case .chatsHeader, .hideAllChatsFolder, .hideStoriesBar, .hideGiftButton, .hideGreetingSticker, .hidePremiumBadges, .hideSponsoredMessages, .unlimitedPinnedChats, .unlimitedFavorites, .localChatTranslation, .paperclipMenu, .paperclipActions, .paperclipPrankImitation, .paperclipPrankSeconds, .paperclipPrankSendSeconds, .inputToolbar, .inputToolbarButtons, .inputTranslateTemplates, .chatSnow, .snowIntensity, .compactChatList, .chatBanners, .chatBannersList, .chatsFooter:
            return AyuCustomizationSection.chats.rawValue
        case .businessBotHeader, .businessBotPinned, .businessBotPinnedLayout, .businessBotPinnedFirst, .businessBotPinnedCompact, .businessBotFooter:
            return AyuCustomizationSection.businessBot.rawValue
        case .bottomBarHeader, .foldersAtBottom, .hideBottomSearch, .compactBottomBar, .bottomBarScrollMode, .bottomBarFooter:
            return AyuCustomizationSection.bottomBar.rawValue
        case .profilesHeader, .showProfileId, .showProfileDC, .showRegistrationDate, .showChatStreak, .hideOwnPhoneNumber, .profilesFooter:
            return AyuCustomizationSection.profiles.rawValue
        case .mediaHeader, .roundVideoBackCamera, .showCameraTile, .cameraTileLivePreview, .cameraTileCompact, .cameraTileNewCamera, .mediaUploadAccelerator, .localVoiceTranscription, .voiceTimeFormat, .voiceTimeRoundVideos, .voiceTimeInPlayer, .replyTimecode, .replyTimecodeMode, .chatVoiceSpeed, .chatVoiceSpeedList, .mediaSendQuality, .mediaFooter:
            return AyuCustomizationSection.media.rawValue
        case .customRoundVideosHeader, .customVideoMessageSpeed, .customRoundVideosFooter:
            return AyuCustomizationSection.customRoundVideos.rawValue
        case .callsHeader, .confirmCalls, .callsFooter:
            return AyuCustomizationSection.calls.rawValue
        case .githubConfigHeader, .syncGithub, .githubConfigFooter:
            return AyuCustomizationSection.githubConfig.rawValue
        case .bannerHeader, .customBanner, .bannerChoose, .bannerFooter:
            return AyuCustomizationSection.banner.rawValue
        case .profileBackgroundHeader, .customProfileBackground, .customProfileBackgroundForOthers, .customProfileBackgroundForSettings, .customProfileBackgroundFromAvatar, .profileBackgroundChoose, .profileBackgroundFooter:
            return AyuCustomizationSection.profileBackground.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .messageScreenshot: return 93
        case .headerButtons: return 111
        case .preferUsernameForNonContacts: return 94
        case .preferUsernameForBots: return 95
        case .buildInfo: return -1
        case .appearanceHeader: return 0
        case .showMessageSeconds: return 1
        case .editedIndicatorAsPencil: return 2
        case .editedIndicatorText: return 90
        case .deletedIndicatorText: return 91
        case .regularEmojiFirst: return 3
        case .doubleTapToEdit: return 4
        case .showExactLastSeen: return 5
        case .showExactLastSeenSeconds: return 6
        case .wideChannelPosts: return 7
        case .showExactViewCounts: return 8
        case .showForwardCount: return 9
        case .appearanceFooter: return 10
        case .chatsHeader: return 11
        case .hideAllChatsFolder: return 12
        case .chatsFooter: return 13
        case .hideStoriesBar: return 99
        case .chatSnow: return 144
        case .snowIntensity: return 145
        case .hideGiftButton: return 100
        case .hideGreetingSticker: return 116
        case .hidePremiumBadges: return 101
        case .hideSponsoredMessages: return 102
        case .localVoiceTranscription: return 103
        case .voiceTimeFormat: return 112
        case .voiceTimeRoundVideos: return 113
        case .voiceTimeInPlayer: return 114
        case .replyTimecode: return 117
        case .replyTimecodeMode: return 118
        case .chatVoiceSpeed: return 119
        case .chatVoiceSpeedList: return 120
        case .showChatStreak: return 121
        case .unlimitedPinnedChats: return 104
        case .settingsIconsHeader: return 105
        case .compactChatList: return 110
        case .chatBanners: return 122
        case .chatBannersList: return 123
        case .businessBotHeader: return 124
        case .businessBotPinned: return 125
        case .businessBotPinnedLayout: return 126
        case .businessBotPinnedFirst: return 127
        case .businessBotPinnedCompact: return 128
        case .businessBotFooter: return 129
        case .mediaSendQuality: return 130
        case .unlimitedFavorites: return 131
        case .localChatTranslation: return 132
        case .paperclipMenu: return 133
        case .paperclipActions: return 134
        case .paperclipPrankImitation: return 135
        case .paperclipPrankSeconds: return 136
        case .paperclipPrankSendSeconds: return 137
        case .inputToolbar: return 138
        case .inputToolbarButtons: return 139
        case .inputTranslateTemplates: return 140
        case .monochromeSettingsIcons: return 106
        case .settingsIconBackground: return 107
        case .settingsIconGlyph: return 108
        case .settingsIconsFooter: return 109
        case .bottomBarHeader: return 14
        case .foldersAtBottom: return 15
        case .hideBottomSearch: return 16
        case .compactBottomBar: return 17
        case .bottomBarScrollMode: return 92
        case .bottomBarFooter: return 18
        case .profilesHeader: return 19
        case .showProfileId: return 20
        case .showProfileDC: return 21
        case .showRegistrationDate: return 22
        case .hideOwnPhoneNumber: return 23
        case .profilesFooter: return 24
        case .mediaHeader: return 25
        case .roundVideoBackCamera: return 26
        case .showCameraTile: return 27
        case .cameraTileLivePreview: return 28
        case .cameraTileCompact: return 115
        case .cameraTileNewCamera: return 142
        case .mediaUploadAccelerator: return 143
        case .mediaFooter: return 29
        case .customRoundVideosHeader: return 96
        case .customVideoMessageSpeed: return 97
        case .customRoundVideosFooter: return 98
        case .callsHeader: return 30
        case .confirmCalls: return 31
        case .callsFooter: return 32
        case .githubConfigHeader: return 33
        case .syncGithub: return 34
        case .githubConfigFooter: return 35
        case .bannerHeader: return 36
        case .customBanner: return 37
        case .bannerChoose: return 38
        case .bannerFooter: return 39
        case .profileBackgroundHeader: return 40
        case .customProfileBackground: return 41
        case .customProfileBackgroundForOthers: return 42
        case .customProfileBackgroundForSettings: return 43
        case .customProfileBackgroundFromAvatar: return 141
        case .profileBackgroundChoose: return 44
        case .profileBackgroundFooter: return 45
        }
    }

    private var sortKey: (Int32, Int) {
        switch self {
        case .messageScreenshot: return (9, 1)
        case .headerButtons: return (11, 1)
        case .preferUsernameForNonContacts: return (9, 2)
        case .preferUsernameForBots: return (9, 3)
        case .editedIndicatorText: return (2, 1)
        case .deletedIndicatorText: return (2, 2)
        case .bottomBarScrollMode: return (17, 1)
        case .showChatStreak: return (22, 1)
        case .hideStoriesBar: return (12, 1)
        case .hideGiftButton: return (12, 2)
        case .hidePremiumBadges: return (12, 3)
        case .hideSponsoredMessages: return (12, 4)
        case .unlimitedPinnedChats: return (12, 5)
        case .unlimitedFavorites: return (12, 6)
        case .compactChatList: return (12, 7)
        case .hideGreetingSticker: return (12, 8)
        case .chatBanners: return (12, 9)
        case .chatBannersList: return (12, 10)
        case .localChatTranslation: return (12, 11)
        case .paperclipMenu: return (12, 12)
        case .paperclipActions: return (12, 13)
        case .paperclipPrankImitation: return (12, 14)
        case .paperclipPrankSeconds: return (12, 15)
        case .paperclipPrankSendSeconds: return (12, 16)
        case .inputToolbar: return (12, 17)
        case .inputToolbarButtons: return (12, 18)
        case .inputTranslateTemplates: return (12, 19)
        case .chatSnow: return (12, 20)
        case .snowIntensity: return (12, 21)
        // Right after the chats section (chatsFooter = 13).
        case .businessBotHeader: return (13, 1)
        case .businessBotPinned: return (13, 2)
        case .businessBotPinnedLayout: return (13, 3)
        case .businessBotPinnedFirst: return (13, 4)
        case .businessBotPinnedCompact: return (13, 5)
        case .businessBotFooter: return (13, 6)
        case .cameraTileCompact: return (28, 1)
        case .cameraTileNewCamera: return (28, 2)
        case .localVoiceTranscription: return (28, 3)
        case .voiceTimeFormat: return (28, 4)
        case .voiceTimeRoundVideos: return (28, 5)
        case .voiceTimeInPlayer: return (28, 6)
        case .replyTimecode: return (28, 7)
        case .replyTimecodeMode: return (28, 8)
        case .chatVoiceSpeed: return (28, 9)
        case .chatVoiceSpeedList: return (28, 10)
        case .mediaSendQuality: return (28, 11)
        case .mediaUploadAccelerator: return (28, 12)
        // After the media section (mediaFooter = 29), in display order.
        case .customRoundVideosHeader: return (29, 1)
        case .customVideoMessageSpeed: return (29, 2)
        case .customRoundVideosFooter: return (29, 3)
        case .bannerHeader: return (29, 4)
        case .customBanner: return (29, 5)
        case .bannerChoose: return (29, 6)
        case .bannerFooter: return (29, 7)
        case .profileBackgroundHeader: return (29, 8)
        case .customProfileBackground: return (29, 9)
        case .customProfileBackgroundForOthers: return (29, 10)
        case .customProfileBackgroundForSettings: return (29, 11)
        case .customProfileBackgroundFromAvatar: return (29, 12)
        case .profileBackgroundChoose: return (29, 13)
        case .profileBackgroundFooter: return (29, 14)
        case .callsHeader: return (29, 15)
        case .confirmCalls: return (29, 16)
        case .callsFooter: return (29, 17)
        case .githubConfigHeader: return (29, 18)
        case .syncGithub: return (29, 19)
        case .githubConfigFooter: return (29, 20)
        // Right after the appearance section.
        case .settingsIconsHeader: return (10, 1)
        case .monochromeSettingsIcons: return (10, 2)
        case .settingsIconBackground: return (10, 3)
        case .settingsIconGlyph: return (10, 4)
        case .settingsIconsFooter: return (10, 5)
        default: return (self.stableId, 0)
        }
    }

    static func <(lhs: AyuCustomizationEntry, rhs: AyuCustomizationEntry) -> Bool {
        // Stable IDs do not encode insertion order for later-added controls.
        return lhs.sortKey < rhs.sortKey
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuCustomizationArguments
        switch self {
        case .messageScreenshot:
            return ItemListDisclosureItem(presentationData: presentationData, title: "Скриншоты сообщений", label: "", sectionId: self.section, style: .blocks, action: arguments.openMessageScreenshot)
        case let .headerButtons(label):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Кнопки шапки", label: label, sectionId: self.section, style: .blocks, action: arguments.openHeaderButtons)
        case let .preferUsernameForNonContacts(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "@username вместо имени незнакомых", value: value, sectionId: self.section, style: .blocks, updated: arguments.updatePreferUsernameForNonContacts)
        case let .preferUsernameForBots(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Также для ботов", value: value, sectionId: self.section, style: .blocks, updated: arguments.updatePreferUsernameForBots)
        case let .bottomBarScrollMode(mode):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Скрытие нижней панели", label: shadowBottomBarScrollLabel(mode), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectBottomBarScrollMode)
        case .buildInfo:
            let bundle = Bundle.main
            let bundleVersion = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
            let bundleBuild = (bundle.infoDictionary?[kCFBundleVersionKey as String] as? String) ?? ""
            return ItemListTextItem(presentationData: presentationData, text: .plain("Shadow \(bundleVersion) (build \(bundleBuild))"), sectionId: self.section)
        case .appearanceHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ОФОРМЛЕНИЕ", sectionId: self.section)
        case let .showMessageSeconds(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Секунды в метках времени", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowMessageSeconds(value)
            })
        case let .editedIndicatorAsPencil(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Значок ✎ вместо «Изменено»", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateEditedIndicatorAsPencil(value)
            })
        case let .editedIndicatorText(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: "Свой значок правки", textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "По умолчанию: ✎", type: .regular(capitalization: false, autocorrection: false), spacing: 8.0, clearType: .always, sectionId: self.section, textUpdated: { updatedText in
                arguments.updateEditedIndicatorText(updatedText)
            }, action: {})
        case let .deletedIndicatorText(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: "Свой значок удалёнки", textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "По умолчанию: 🗑", type: .regular(capitalization: false, autocorrection: false), spacing: 8.0, clearType: .always, sectionId: self.section, textUpdated: { updatedText in
                arguments.updateDeletedIndicatorText(updatedText)
            }, action: {})
        case let .regularEmojiFirst(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Обычные эмодзи в начале клавиатуры", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateRegularEmojiFirst(value)
            })
        case let .doubleTapToEdit(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Двойной тап — редактирование", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateDoubleTapToEdit(value)
            })
        case let .showExactLastSeen(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Точное время последнего захода", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowExactLastSeen(value)
            })
        case let .showExactLastSeenSeconds(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Секунды у последнего захода", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowExactLastSeenSeconds(value)
            })
        case let .wideChannelPosts(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Широкие посты в каналах", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateWideChannelPosts(value)
            })
        case let .showExactViewCounts(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Точные просмотры на постах", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowExactViewCounts(value)
            })
        case let .showForwardCount(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Счётчик пересылок", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowForwardCount(value)
            })
        case .appearanceFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("«Секунды в метках времени» показывают ЧЧ:ММ:СС вместо ЧЧ:ММ. «Двойной тап — редактирование» открывает редактирование при двойном нажатии на своё сообщение. «Точное время последнего захода» вместо «был в сети час назад» показывает точное время, например «был в сети сегодня в 12:10»; дополнительный переключатель «Секунды у последнего захода» добавляет к нему секунды («12:10:12»). «Широкие посты в каналах» отображают сообщения каналов на увеличенную ширину — удобно для длинных постов и статей. Влияет только на каналы: личные чаты и группы не меняются. «Точные просмотры на постах» показывают полное число просмотров (5678) вместо сокращённого (5.6K). «Счётчик пересылок» показывает рядом со временем, сколько раз сообщение переслали (приходит только для постов в каналах, как и просмотры)."), sectionId: self.section)
        case .chatsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ЧАТЫ", sectionId: self.section)
        case let .hideAllChatsFolder(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть папку «Все чаты»", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideAllChatsFolder(value)
            })
        case .settingsIconsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИКОНКИ НАСТРОЕК", sectionId: self.section)
        case let .monochromeSettingsIcons(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Одноцветные иконки", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.monochromeSettingsIcons = value }
            })
        case let .settingsIconBackground(color):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Цвет фона", label: shadowHexColorString(color), sectionId: self.section, style: .blocks, action: {
                arguments.pickSettingsIconColor(true)
            })
        case let .settingsIconGlyph(color):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Цвет значка", label: shadowHexColorString(color), sectionId: self.section, style: .blocks, action: {
                arguments.pickSettingsIconColor(false)
            })
        case .settingsIconsFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Как тонированные иконки iOS: все иконки в настройках Telegram и Shadow получают один цвет фона и один цвет значка. Например, тёмно-серый фон и белый значок. Иконки мини-приложений не меняются."), sectionId: self.section)
        case let .chatSnow(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Снег во всём приложении", text: "При энергосбережении снег становится слабее. При включённом «Уменьшении движения» в iOS снег отключается.", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.chatSnow = value }
            })
        case let .snowIntensity(intensity):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Интенсивность снега", label: intensity.title, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectSnowIntensity)
        case let .hideStoriesBar(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть истории", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.hideStoriesBar = value }
            })
        case let .hideGreetingSticker(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть приветственный стикер", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.hideGreetingSticker = value }
            })
        case let .hideGiftButton(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть кнопку подарка", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.hideGiftButton = value }
            })
        case let .hidePremiumBadges(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть значки Premium у имён", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.hidePremiumBadges = value }
            })
        case let .hideSponsoredMessages(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть рекламу в каналах", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.hideSponsoredMessages = value }
            })
        case let .unlimitedPinnedChats(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Безлимитные закрепы", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.unlimitedPinnedChats = value }
            })
        case let .localChatTranslation(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Перевод чатов на устройстве", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.localChatTranslation = value }
            })
        case let .paperclipMenu(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Меню скрепки", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.paperclipMenu = value }
            })
        case let .paperclipActions(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Действия скрепки", label: "\(count) из \(ShadowPaperclip.maxActions)", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.openPaperclipActions)
        case let .paperclipPrankImitation(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Приколы: имитировать запись", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.paperclipPrankImitation = value }
            })
        case let .paperclipPrankSeconds(seconds):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Секунд записи", label: "\(seconds) с", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.editPaperclipPrankSeconds)
        case let .paperclipPrankSendSeconds(seconds):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Секунд отправки", label: seconds == 0 ? "Выкл." : "\(seconds) с", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.editPaperclipPrankSendSeconds)
        case let .inputToolbar(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Панель форматирования", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.inputToolbar = value }
            })
        case let .inputToolbarButtons(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Кнопки панели", label: "\(count)", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.openInputToolbarButtons)
        case let .inputTranslateTemplates(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Шаблоны перевода", label: "\(count) из \(ShadowInputTranslation.maxTemplates)", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.openInputTranslateTemplates)
        case let .unlimitedFavorites(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Безлимитное избранное", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.unlimitedFavorites = value }
            })
        case let .compactChatList(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Компактный список чатов", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.compactChatList = value }
            })
        case let .chatBanners(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Фоны чатов", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.chatBannersEnabled = value }
            })
        case let .chatBannersList(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Фото и чаты", label: count == 0 ? "Нет" : "\(count) фото", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.openChatBanners)
        case let .localVoiceTranscription(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Расшифровка голосовых на устройстве", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.localVoiceTranscription = value }
            })
        case let .mediaSendQuality(value):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Качество фото", label: ShadowMediaSendQuality.title(value), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectMediaSendQuality)
        case let .voiceTimeFormat(format):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Время на голосовых", label: ShadowVoiceTime.title(format), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectVoiceTimeFormat)
        case let .voiceTimeRoundVideos(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Также на кружках", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.voiceTimeRoundVideos = value }
            })
        case let .voiceTimeInPlayer(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Время в верхнем плеере", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.voiceTimeInPlayer = value }
            })
        case let .replyTimecode(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Тайм-код в ответах", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.replyTimecode = value }
            })
        case let .replyTimecodeMode(mode):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Режим тайм-кода", label: ShadowReplyTimecode.modeTitle(mode), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectReplyTimecodeMode)
        case let .chatVoiceSpeed(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Своя скорость для чатов", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.chatVoiceSpeed = value }
            })
        case let .chatVoiceSpeedList(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Чаты со своей скоростью", label: count == 0 ? "Нет" : "\(count)", labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.openChatVoiceSpeeds)
        case .chatsFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("«Скрыть папку «Все чаты»» убирает эту вкладку, остальные папки работают. «Скрыть истории» убирает ленту историй над списком чатов. «Скрыть кнопку подарка» убирает подарок из поля ввода. «Скрыть приветственный стикер» убирает карточку со стикером в пустом чате с незнакомым. «Скрыть значки Premium» убирает звёздочку и эмодзи-статус рядом с именами (галочки верификации остаются). «Скрыть рекламу в каналах» — спонсорские сообщения не загружаются; применяется при следующем открытии канала. «Безлимитные закрепы» снимают ограничение на закрепы в списке чатов, архиве, папках, «Избранном» и темах форумов; всё сверх лимита Telegram хранится только на этом устройстве. «Перевод чатов на устройстве»: панель «Перевести» в чатах на другом языке без Premium, перевод делает iPhone (Apple, iOS 18+; язык при первом использовании скачивается в настройках iOS), Telegram текст не получает. «Безлимитное избранное»: стикеры и GIF сверх лимита Telegram (5 стикеров, с Premium 10; 200 GIF) не вытесняются, лишние хранятся только на этом устройстве. «Фоны чатов» ставят своё фото под строку выбранных чатов в списке (все папки и архив); фото хранятся только на этом устройстве. «Меню скрепки»: зажми скрепку в чате — откроются быстрые действия, выбранные в «Действиях скрепки» (до 20): имитация («печатает», «записывает голосовое», «записывает кружок»…, пока не остановишь в том же меню) и приколы, которые уходят в чат без автора. С «Имитировать запись» перед голосовым или кружком собеседник сначала видит «записывает…». Выключено — скрепка как в Telegram."), sectionId: self.section)
        case .businessBotHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "БИЗНЕС-БОТ И ЗАКРЕП", sectionId: self.section)
        case let .businessBotPinned(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Закреп при бизнес-боте", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.businessBotPinned = value }
            })
        case let .businessBotPinnedLayout(layout):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Вид", label: ShadowBusinessBotPanel.Layout.normalized(layout).title, labelStyle: .detailText, sectionId: self.section, style: .blocks, action: arguments.selectBusinessBotPinnedLayout)
        case let .businessBotPinnedFirst(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Закреп первым", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.businessBotPinnedFirst = value }
            })
        case let .businessBotPinnedCompact(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Бот без имени", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.businessBotPinnedCompact = value }
            })
        case .businessBotFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Когда чатом управляет бизнес-бот, Telegram прячет закреплённое сообщение. Здесь оба видны сразу: у бота остаются «Стоп»/«Старт» и меню настроек, закреп по нажатию листает закрепы, по зажатию открывает их список. «Закреп первым» ставит закреп слева или сверху. «Бот без имени» в режиме «Пополам» оставляет боту только аватарку и кнопки. Выключено — как в Telegram: панель бота вместо закрепа."), sectionId: self.section)
        case .bottomBarHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "НИЖНИЙ ИНТЕРФЕЙС", sectionId: self.section)
        case let .foldersAtBottom(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Папки снизу", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateFoldersAtBottom(value)
            })
        case let .hideBottomSearch(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Убрать поиск снизу", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideBottomSearch(value)
            })
        case let .compactBottomBar(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Уменьшить интерфейс снизу", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCompactBottomBar(value)
            })
        case .bottomBarFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("«Папки снизу» показывают папки чатов над нижней панелью. «Убрать поиск снизу» скрывает нижнюю кнопку поиска, чтобы поиск не дублировался (верхняя строка поиска не затрагивается). «Уменьшить интерфейс снизу» делает нижнюю панель компактнее. Все три переключателя работают независимо. Режим «Скрывать при прокрутке вверх и вниз» возвращает панель после полной остановки списка, включая инерцию."), sectionId: self.section)
        case .profilesHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ПРОФИЛЬ", sectionId: self.section)
        case let .showProfileId(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "ID профиля (Bot API)", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowProfileId(value)
            })
        case let .showProfileDC(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Дата-центр (DC)", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowProfileDC(value)
            })
        case let .showRegistrationDate(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Дата регистрации", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowRegistrationDate(value)
            })
        case let .showChatStreak(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Дни подряд в профиле", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.showChatStreak = value }
            })
        case let .hideOwnPhoneNumber(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрыть свой номер", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideOwnPhoneNumber(value)
            })
        case .profilesFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Показывать в профилях пользователей, ботов и каналов дополнительные поля: числовой ID (в формате Bot API, копируется по удержанию), дата-центр фото профиля и дату регистрации. Если Telegram сообщил месяц регистрации, показывается он; иначе дата запрашивается у @ayugrambot (бот видит, чей ID проверяли) или оценивается по ID — такие значения помечены «≈».\n\n«Дни подряд в профиле» — строка «Общаемся N дней подряд» у собеседника, с 2 дней: считаются дни, когда писали оба (реакции и звонки не в счёт), сегодняшний день серию не обрывает.\n\n«Скрыть свой номер» полностью убирает плашку с вашим номером телефона в настройках/профиле."), sectionId: self.section)
        case .mediaHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "МЕДИА", sectionId: self.section)
        case let .roundVideoBackCamera(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Кружки на заднюю камеру", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateRoundVideoBackCamera(value)
            })
        case let .showCameraTile(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Камера в галерее", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowCameraTile(value)
            })
        case let .cameraTileLivePreview(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Живой предпросмотр камеры", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCameraTileLivePreview(value)
            })
        case let .cameraTileCompact(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Компактная плитка камеры", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.cameraTileCompact = value }
            })
        case let .cameraTileNewCamera(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Новая камера в галерее", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.cameraTileNewCamera = value }
            })
        case let .mediaUploadAccelerator(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Ускорение отправки медиа", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSetting { $0.mediaUploadAccelerator = value }
            })
        case .mediaFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Начинать запись видеосообщений («кружков») с задней камеры. Во время записи можно переключиться на фронтальную. «Камера в галерее» показывает плитку камеры первой ячейкой в галерее вложений. «Живой предпросмотр камеры» запускает в этой плитке видео с камеры вживую вместо статичной иконки. «Компактная плитка камеры» занимает одну ячейку вместо двух — в первом ряду видно больше медиа. «Новая камера в галерее» открывает из плитки камеру Telegram 13.2; выключено — прежняя камера, как до 2.3.0. «Расшифровка голосовых на устройстве» без Premium распознаёт речь прямо на телефоне — аудио никуда не отправляется. «Время на голосовых» меняет время под голосовым во время прослушивания: сколько осталось (как в Telegram), сколько прошло, «прошло / всего», «-осталось / всего» или процент; пока голосовое не играет, видна его длина. «Также на кружках» применяет тот же формат к видеосообщениям, «Время в верхнем плеере» добавляет его в полоску плеера над чатом. «Тайм-код в ответах»: ответ текстом на недослушанное голосовое или кружок начинается с момента, где вы остановились, например «0:53 текст»; собеседник нажимает на 0:53 и слушает с этого места. Режим «Спрашивать» показывает окно при отправке, ответ в нём можно запомнить для чата на 30 минут. «Своя скорость для чатов»: кнопка скорости в полоске плеера меняет скорость голосовых только того чата, откуда играет голосовое, общая скорость остаётся прежней. «Качество фото»: «Всегда HD» открывает галерею сразу в HD, «Без сжатия» отправляет фото и видео файлом (кроме спойлеров, платных и секретных чатов). «Ускорение отправки медиа» грузит файлы крупными частями, в несколько потоков, а файлы альбома — по нескольку сразу (и видео следующего файла сжимается, пока грузится предыдущий). Выключено — отправка как в Telegram. Если что-то идёт не так, выключите."), sectionId: self.section)
        case .customRoundVideosHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "КАСТОМНЫЕ КРУЖКИ", sectionId: self.section)
        case let .customVideoMessageSpeed(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Кастомная скорость кружков", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomVideoMessageSpeed(value)
            })
        case .customRoundVideosFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("После записи кружка появится кнопка скорости: от 0.5× до 3×. Меняет видео и звук перед отправкой."), sectionId: self.section)
        case .callsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ЗВОНКИ", sectionId: self.section)
        case let .confirmCalls(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Подтверждение звонков", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateConfirmCalls(value)
            })
        case .callsFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Перед аудио- или видеозвонком запрашивать подтверждение — защита от случайного нажатия. Не влияет на входящие звонки."), sectionId: self.section)
        case .githubConfigHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ЗНАЧКИ", sectionId: self.section)
        case .syncGithub:
            return ItemListActionItem(presentationData: presentationData, title: "Синхронизировать с GitHub", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.syncGitConfig()
            })
        case .githubConfigFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Значки профилей и каналов из GitHub. Обновляются сами при запуске, кнопка — сразу."), sectionId: self.section)
        case .bannerHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "БАННЕР", sectionId: self.section)
        case let .customBanner(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Кастомный баннер", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomBanner(value)
            })
        case .bannerChoose:
            return ItemListActionItem(presentationData: presentationData, title: "Выбрать изображение", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.chooseBanner()
            })
        case .bannerFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Отображает выбранное изображение как фон верхней части списка чатов (за историями, заголовком и поиском). Внизу баннера — затемнение для читаемости текста. Выключите переключатель, чтобы вернуть стандартный вид."), sectionId: self.section)
        case .profileBackgroundHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ФОН ПРОФИЛЯ", sectionId: self.section)
        case let .customProfileBackground(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Кастомный фон профиля", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomProfileBackground(value)
            })
        case let .customProfileBackgroundForOthers(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Применять для всех профилей", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomProfileBackgroundForOthers(value)
            })
        case let .customProfileBackgroundForSettings(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Применять в Settings", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomProfileBackgroundForSettings(value)
            })
        case let .customProfileBackgroundFromAvatar(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Фон из аватарки", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateCustomProfileBackgroundFromAvatar(value)
            })
        case .profileBackgroundChoose:
            return ItemListActionItem(presentationData: presentationData, title: "Выбрать изображение", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.chooseProfileBackground()
            })
        case .profileBackgroundFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Отображает выбранное изображение как фон верхней части экрана «Мой профиль» (за аватаром и именем), с затемнением по всей области для читаемости и плавным переходом в обычный фон внизу. Работает только визуально в интерфейсе Shadow и видно только вам — другие пользователи и другие устройства видят обычный профиль. Заменяет собой стандартный цвет/эмодзи-статус профиля, если он у вас включён."), sectionId: self.section)
        }
    }
}

private func ayuCustomizationEntries(settings: AyuGramSettings, chatVoiceSpeedCount: Int = 0, chatBannersCount: Int = 0) -> [AyuCustomizationEntry] {
    var entries: [AyuCustomizationEntry] = []

    entries.append(.buildInfo)
    entries.append(.appearanceHeader)
    entries.append(.showMessageSeconds(settings.showMessageSeconds))
    entries.append(.editedIndicatorAsPencil(settings.editedIndicatorAsPencil))
    entries.append(.editedIndicatorText(settings.editedIndicatorText))
    entries.append(.deletedIndicatorText(settings.deletedIndicatorText))
    entries.append(.regularEmojiFirst(settings.regularEmojiFirst))
    entries.append(.doubleTapToEdit(settings.doubleTapToEdit))
    entries.append(.showExactLastSeen(settings.showExactLastSeen))
    if settings.showExactLastSeen {
        entries.append(.showExactLastSeenSeconds(settings.showExactLastSeenSeconds))
    }
    entries.append(.wideChannelPosts(settings.wideChannelPosts))
    entries.append(.showExactViewCounts(settings.showExactViewCounts))
    entries.append(.showForwardCount(settings.showForwardCount))
    entries.append(.messageScreenshot)
    entries.append(.preferUsernameForNonContacts(settings.preferUsernameForNonContacts))
    if settings.preferUsernameForNonContacts {
        entries.append(.preferUsernameForBots(settings.preferUsernameForBots))
    }
    entries.append(.appearanceFooter)

    entries.append(.settingsIconsHeader)
    entries.append(.monochromeSettingsIcons(settings.monochromeSettingsIcons))
    if settings.monochromeSettingsIcons {
        entries.append(.settingsIconBackground(settings.settingsIconBackgroundColor))
        entries.append(.settingsIconGlyph(settings.settingsIconGlyphColor))
    }
    entries.append(.settingsIconsFooter)

    entries.append(.chatsHeader)
    entries.append(.headerButtons(settings.headerButtons.isStock ? "Стандартные" : "Свои"))
    entries.append(.hideAllChatsFolder(settings.hideAllChatsFolder))
    entries.append(.hideStoriesBar(settings.hideStoriesBar))
    entries.append(.hideGiftButton(settings.hideGiftButton))
    entries.append(.hidePremiumBadges(settings.hidePremiumBadges))
    entries.append(.hideSponsoredMessages(settings.hideSponsoredMessages))
    entries.append(.unlimitedPinnedChats(settings.unlimitedPinnedChats))
    entries.append(.unlimitedFavorites(settings.unlimitedFavorites))
    entries.append(.compactChatList(settings.compactChatList))
    entries.append(.hideGreetingSticker(settings.hideGreetingSticker))
    entries.append(.chatBanners(settings.chatBannersEnabled))
    if settings.chatBannersEnabled {
        entries.append(.chatBannersList(chatBannersCount))
    }
    entries.append(.localChatTranslation(settings.localChatTranslation))
    entries.append(.paperclipMenu(settings.paperclipMenu))
    if settings.paperclipMenu {
        entries.append(.paperclipActions(ShadowPaperclip.parseActions(settings.paperclipActions).count))
        entries.append(.paperclipPrankImitation(settings.paperclipPrankImitation))
        if settings.paperclipPrankImitation {
            entries.append(.paperclipPrankSeconds(settings.paperclipPrankSeconds))
            entries.append(.paperclipPrankSendSeconds(settings.paperclipPrankSendSeconds))
        }
    }
    entries.append(.inputToolbar(settings.inputToolbar))
    if settings.inputToolbar {
        entries.append(.inputToolbarButtons(ShadowInputToolbar.parseButtons(settings.inputToolbarButtons).count))
    }
    entries.append(.inputTranslateTemplates(ShadowInputTranslation.parseTemplates(settings.inputTranslateTemplates).count))
    entries.append(.chatSnow(settings.chatSnow))
    if settings.chatSnow {
        entries.append(.snowIntensity(ShadowSnowIntensity(rawValue: settings.chatSnowIntensity) ?? .normal))
    }
    entries.append(.chatsFooter)

    entries.append(.businessBotHeader)
    entries.append(.businessBotPinned(settings.businessBotPinned))
    if settings.businessBotPinned {
        let layout = ShadowBusinessBotPanel.Layout.normalized(settings.businessBotPinnedLayout)
        entries.append(.businessBotPinnedLayout(layout.rawValue))
        if layout != .pinnedOnly {
            entries.append(.businessBotPinnedFirst(settings.businessBotPinnedFirst))
        }
        if layout == .split {
            entries.append(.businessBotPinnedCompact(settings.businessBotPinnedCompact))
        }
    }
    entries.append(.businessBotFooter)

    entries.append(.bottomBarHeader)
    entries.append(.foldersAtBottom(settings.foldersAtBottom))
    entries.append(.hideBottomSearch(settings.hideBottomSearch))
    entries.append(.compactBottomBar(settings.compactBottomBar))
    entries.append(.bottomBarScrollMode(settings.bottomBarScrollMode))
    entries.append(.bottomBarFooter)

    entries.append(.profilesHeader)
    entries.append(.showProfileId(settings.showProfileId))
    entries.append(.showProfileDC(settings.showProfileDC))
    entries.append(.showRegistrationDate(settings.showRegistrationDate))
    entries.append(.showChatStreak(settings.showChatStreak))
    entries.append(.hideOwnPhoneNumber(settings.hideOwnPhoneNumber))
    entries.append(.profilesFooter)

    entries.append(.mediaHeader)
    entries.append(.roundVideoBackCamera(settings.roundVideoUseBackCamera))
    entries.append(.showCameraTile(settings.showCameraTile))
    entries.append(.cameraTileLivePreview(settings.cameraTileLivePreview))
    entries.append(.cameraTileCompact(settings.cameraTileCompact))
    entries.append(.cameraTileNewCamera(settings.cameraTileNewCamera))
    entries.append(.localVoiceTranscription(settings.localVoiceTranscription))
    entries.append(.voiceTimeFormat(settings.voiceTimeFormat))
    entries.append(.voiceTimeRoundVideos(settings.voiceTimeRoundVideos))
    entries.append(.voiceTimeInPlayer(settings.voiceTimeInPlayer))
    entries.append(.replyTimecode(settings.replyTimecode))
    if settings.replyTimecode {
        entries.append(.replyTimecodeMode(settings.replyTimecodeMode))
    }
    entries.append(.chatVoiceSpeed(settings.chatVoiceSpeed))
    if settings.chatVoiceSpeed {
        entries.append(.chatVoiceSpeedList(chatVoiceSpeedCount))
    }
    entries.append(.mediaSendQuality(settings.mediaSendQuality))
    entries.append(.mediaUploadAccelerator(settings.mediaUploadAccelerator))
    entries.append(.mediaFooter)

    entries.append(.customRoundVideosHeader)
    entries.append(.customVideoMessageSpeed(settings.customVideoMessageSpeed))
    entries.append(.customRoundVideosFooter)

    entries.append(.bannerHeader)
    entries.append(.customBanner(settings.customBannerEnabled))
    if settings.customBannerEnabled {
        entries.append(.bannerChoose)
    }
    entries.append(.bannerFooter)

    entries.append(.profileBackgroundHeader)
    entries.append(.customProfileBackground(settings.customProfileBackgroundEnabled))
    if settings.customProfileBackgroundEnabled {
        entries.append(.customProfileBackgroundForOthers(settings.customProfileBackgroundForOthers))
        entries.append(.customProfileBackgroundForSettings(settings.customProfileBackgroundForSettings))
        entries.append(.customProfileBackgroundFromAvatar(settings.customProfileBackgroundFromAvatar))
        entries.append(.profileBackgroundChoose)
    }
    entries.append(.profileBackgroundFooter)

    entries.append(.callsHeader)
    entries.append(.confirmCalls(settings.confirmCalls))
    entries.append(.callsFooter)

    // Shadow: the badge sync button is hidden; badges refresh by themselves on
    // launch (startGitConfigIfNeeded).

    return entries
}

// Which customization sections each hub part shows.
private extension ShadowCustomizationPart {
    var sections: [AyuCustomizationSection] {
        switch self {
        case .messages: return [.appearance]
        case .chats: return [.chats, .businessBot, .bottomBar, .calls]
        case .profiles: return [.profiles, .banner, .profileBackground]
        case .media: return [.media, .customRoundVideos]
        case .icons: return [.settingsIcons]
        }
    }

    func contains(_ section: ItemListSectionId) -> Bool {
        return self.sections.contains(where: { $0.rawValue == section })
    }
}

// The part that shows a focused row (search result or shadow:// link); a row
// hidden behind its parent toggle is looked up by the parent.
private func shadowCustomizationPart(for focus: ShadowSettingsSearchItem) -> ShadowCustomizationPart? {
    let entries = ayuCustomizationEntries(settings: ayuGramSettingsCurrent)
    let entry = entries.first(where: { $0.stableId == focus.entryId }) ?? focus.parentEntryId.flatMap { parentId in entries.first(where: { $0.stableId == parentId }) }
    guard let entry else {
        return nil
    }
    return ShadowCustomizationPart.allCases.first(where: { $0.contains(entry.section) })
}

// part nil: the whole screen (shadow://customization). With a focus and no
// part, the part holding the focused row.
func ayuCustomizationController(context: AccountContext, focus: ShadowSettingsSearchItem? = nil, part requestedPart: ShadowCustomizationPart? = nil) -> ViewController {
    let part = requestedPart ?? focus.flatMap { shadowCustomizationPart(for: $0) }
    let linkRows = ShadowSettingsLinkRows()
    var focusedIndex: Int?
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var presentBannerImagePickerImpl: (() -> Void)?
    var presentProfileBackgroundImagePickerImpl: (() -> Void)?

    let arguments = AyuCustomizationArguments(
        updateShowMessageSeconds: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showMessageSeconds = value; return s }
        },
        updateEditedIndicatorAsPencil: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.editedIndicatorAsPencil = value; return s }
        },
        updateEditedIndicatorText: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.editedIndicatorText = value; return s }
        },
        updateDeletedIndicatorText: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.deletedIndicatorText = value; return s }
        },
        updateRegularEmojiFirst: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.regularEmojiFirst = value; return s }
        },
        updateDoubleTapToEdit: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.doubleTapToEdit = value; return s }
        },
        updateShowExactLastSeen: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showExactLastSeen = value; return s }
        },
        updateShowExactLastSeenSeconds: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showExactLastSeenSeconds = value; return s }
        },
        updateWideChannelPosts: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.wideChannelPosts = value; return s }
        },
        updateShowExactViewCounts: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showExactViewCounts = value; return s }
        },
        updateShowForwardCount: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showForwardCount = value; return s }
        },
        updateRoundVideoBackCamera: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.roundVideoUseBackCamera = value; return s }
        },
        updateCustomVideoMessageSpeed: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customVideoMessageSpeed = value; return s }
        },
        updateShowCameraTile: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showCameraTile = value; return s }
        },
        updateCameraTileLivePreview: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.cameraTileLivePreview = value; return s }
        },
        updateConfirmCalls: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.confirmCalls = value; return s }
        },
        updateHideAllChatsFolder: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideAllChatsFolder = value; return s }
        },
        updateFoldersAtBottom: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.foldersAtBottom = value; return s }
        },
        updateHideBottomSearch: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideBottomSearch = value; return s }
        },
        updateCompactBottomBar: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.compactBottomBar = value; return s }
        },
        selectBottomBarScrollMode: {
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let sheet = ActionSheetController(presentationData: data)
            let items: [ActionSheetItem] = (0...3).map { mode in
                ActionSheetButtonItem(title: shadowBottomBarScrollLabel(Int32(mode)), action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    ayuUpdateSettings(context: context) { var settings = $0; settings.bottomBarScrollMode = Int32(mode); return settings }
                })
            }
            sheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
            ])
            presentControllerImpl?(sheet, nil)
        },
        updateShowProfileId: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showProfileId = value; return s }
        },
        updateShowProfileDC: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showProfileDC = value; return s }
        },
        updateShowRegistrationDate: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showRegistrationDate = value; return s }
        },
        updateHideOwnPhoneNumber: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideOwnPhoneNumber = value; return s }
        },
        syncGitConfig: {
            refreshGitConfig(completion: { success in
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let text = success ? "Значки обновлены с GitHub." : "Не удалось связаться с GitHub. Попробуйте позже."
                presentControllerImpl?(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), nil)
            })
        },
        updateCustomBanner: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customBannerEnabled = value; return s }
            if !value {
                // Turning the banner off also drops the stored image, so re-enabling
                // starts clean.
                let _ = AyuSavedMedia.removeBanner(basePath: context.account.postbox.mediaBox.basePath)
            }
        },
        chooseBanner: {
            presentBannerImagePickerImpl?()
        },
        updateCustomProfileBackground: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customProfileBackgroundEnabled = value; return s }
            if !value {
                let _ = AyuSavedMedia.removeProfileBackground(basePath: context.account.postbox.mediaBox.basePath)
            }
        },
        updateCustomProfileBackgroundForOthers: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customProfileBackgroundForOthers = value; return s }
        },
        updateCustomProfileBackgroundForSettings: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customProfileBackgroundForSettings = value; return s }
        },
        updateCustomProfileBackgroundFromAvatar: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.customProfileBackgroundFromAvatar = value; return s }
        },
        chooseProfileBackground: {
            presentProfileBackgroundImagePickerImpl?()
        }
    )

    let chatBannersCount: Signal<Int, NoError> = shadowChatBannersCount(context: context)
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        ayuGramSettings(postbox: context.account.postbox),
        shadowChatVoiceSpeedCount(context: context),
        chatBannersCount
    )
    |> deliverOnMainQueue
    |> map { presentationData, settings, chatVoiceSpeedCount, chatBannersCount -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(part?.title ?? "Кастомизация"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let allEntries = ayuCustomizationEntries(settings: settings, chatVoiceSpeedCount: chatVoiceSpeedCount, chatBannersCount: chatBannersCount)
        let entries = part.map { part in allEntries.filter { part.contains($0.section) } } ?? allEntries
        linkRows.stableIds = entries.map { $0.stableId }
        focusedIndex = shadowSettingsFocusIndex(stableIds: entries.map { $0.stableId }, target: focus)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: shadowSettingsInitialScroll(index: focusedIndex), animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    shadowSettingsInstallLinkMenu(controller: controller, context: context, screen: "customization", rows: linkRows)
    if focus != nil {
        shadowSettingsInstallFocus(controller: controller, index: { focusedIndex }, color: shadowSettingsPulseColor(context.sharedContext.currentPresentationData.with { $0 }.theme))
    }
    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }

    // Shadow: present the system photo picker, then persist the picked image as
    // the custom banner via AyuSavedMedia. The delegate keeps a strong reference
    // to itself until the picker finishes, so it isn't deallocated mid-flow.
    presentBannerImagePickerImpl = { [weak controller] in
        guard let controller = controller else {
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.image"]
        let delegate = BannerImagePickerDelegate(completion: { image in
            guard let image = image, let data = image.jpegData(compressionQuality: 0.9) else {
                return
            }
            let _ = AyuSavedMedia.saveBanner(basePath: context.account.postbox.mediaBox.basePath, jpegData: data)
            ayuUpdateSettings(context: context) { var s = $0; s.customBannerEnabled = true; return s }
        })
        delegate.retainSelf()
        picker.delegate = delegate
        controller.view.window?.rootViewController?.present(picker, animated: true)
    }

    // Same picker pattern for the "Мой профиль" custom background.
    presentProfileBackgroundImagePickerImpl = { [weak controller] in
        guard let controller = controller else {
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.image"]
        let delegate = BannerImagePickerDelegate(completion: { image in
            guard let image = image, let data = image.jpegData(compressionQuality: 0.9) else {
                return
            }
            let _ = AyuSavedMedia.saveProfileBackground(basePath: context.account.postbox.mediaBox.basePath, jpegData: data)
            ayuUpdateSettings(context: context) { var s = $0; s.customProfileBackgroundEnabled = true; return s }
        })
        delegate.retainSelf()
        picker.delegate = delegate
        controller.view.window?.rootViewController?.present(picker, animated: true)
    }
    arguments.updateSetting = { f in
        ayuUpdateSettings(context: context) { current in
            var current = current
            f(&current)
            return current
        }
    }
    arguments.pickSettingsIconColor = { [weak arguments] isBackground in
        let current = ayuGramSettingsCurrent
        let value = isBackground ? current.settingsIconBackgroundColor : current.settingsIconGlyphColor
        ShadowColorPicker.present(context: context, title: isBackground ? "Цвет фона иконок" : "Цвет значков", color: UIColor(rgb: UInt32(truncatingIfNeeded: value) & 0xFFFFFF), completion: { color in
            let rgb = shadowRGBValue(color)
            arguments?.updateSetting { settings in
                if isBackground {
                    settings.settingsIconBackgroundColor = rgb
                } else {
                    settings.settingsIconGlyphColor = rgb
                }
            }
        })
    }
    arguments.openMessageScreenshot = { [weak controller] in
        controller?.push(shadowMessageScreenshotSettingsController(context: context))
    }
    arguments.openHeaderButtons = { [weak controller] in
        controller?.push(shadowHeaderButtonsController(context: context))
    }
    arguments.selectVoiceTimeFormat = {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "Пример: голосовое 1:14, прослушано 0:22", parseMarkdown: false)]
        for format in ShadowVoiceTime.formats {
            items.append(ActionSheetButtonItem(title: "\(ShadowVoiceTime.title(format)) — \(ShadowVoiceTime.example(format))", action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var settings = $0; settings.voiceTimeFormat = format; return settings }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet, nil)
    }
    arguments.openChatVoiceSpeeds = { [weak controller] in
        controller?.push(shadowChatVoiceSpeedController(context: context))
    }
    arguments.openChatBanners = { [weak controller] in
        controller?.push(shadowChatBannersController(context: context))
    }
    arguments.openPaperclipActions = { [weak controller] in
        controller?.push(shadowPaperclipActionsController(context: context))
    }
    arguments.openInputToolbarButtons = { [weak controller] in
        controller?.push(shadowInputToolbarButtonsController(context: context))
    }
    arguments.openInputTranslateTemplates = { [weak controller] in
        controller?.push(shadowInputTranslateTemplatesController(context: context))
    }
    arguments.editPaperclipPrankSeconds = {
        let current = currentAyuGramSettings(accountId: context.account.id).paperclipPrankSeconds
        let range = ShadowPaperclip.prankSecondsRange
        presentControllerImpl?(promptController(context: context, text: "Секунд записи", subtitle: "Сколько собеседник видит «записывает…» перед приколом: от \(range.lowerBound) до \(range.upperBound)", value: "\(current)", placeholder: "\(ShadowPaperclip.defaultPrankSeconds)", characterLimit: 2, apply: { value in
            guard let value else {
                return
            }
            guard let number = Int32(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return
            }
            ayuUpdateSettings(context: context) { var settings = $0; settings.paperclipPrankSeconds = ShadowPaperclip.normalizedPrankSeconds(number); return settings }
        }), nil)
    }
    arguments.editPaperclipPrankSendSeconds = {
        let current = currentAyuGramSettings(accountId: context.account.id).paperclipPrankSendSeconds
        let range = ShadowPaperclip.prankSendSecondsRange
        presentControllerImpl?(promptController(context: context, text: "Секунд отправки", subtitle: "Сколько после «записывает…» собеседник видит «отправляет голосовое / кружок»: от \(range.lowerBound) до \(range.upperBound), 0 — сразу отправить", value: "\(current)", placeholder: "\(ShadowPaperclip.defaultPrankSendSeconds)", characterLimit: 2, apply: { value in
            guard let value else {
                return
            }
            guard let number = Int32(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return
            }
            ayuUpdateSettings(context: context) { var settings = $0; settings.paperclipPrankSendSeconds = ShadowPaperclip.normalizedPrankSendSeconds(number); return settings }
        }), nil)
    }
    arguments.selectMediaSendQuality = {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "Как отправлять фото и видео из галереи", parseMarkdown: false)]
        let details: [Int32: String] = [ShadowMediaSendQuality.stock: "запоминает выбор HD", ShadowMediaSendQuality.alwaysHD: "каждый раз в HD", ShadowMediaSendQuality.file: "файлом, в исходном качестве"]
        for value in ShadowMediaSendQuality.values {
            items.append(ActionSheetButtonItem(title: "\(ShadowMediaSendQuality.title(value)) — \(details[value] ?? "")", action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var settings = $0; settings.mediaSendQuality = value; return settings }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet, nil)
    }
    arguments.selectSnowIntensity = {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        let items: [ActionSheetItem] = ShadowSnowIntensity.allCases.map { intensity in
            return ActionSheetButtonItem(title: intensity.title, action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { current in
                    var settings = current
                    settings.chatSnowIntensity = intensity.rawValue
                    return settings
                }
            })
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet, nil)
    }
    arguments.selectBusinessBotPinnedLayout = {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "Как показывать бизнес-бота и закреп", parseMarkdown: false)]
        for layout in ShadowBusinessBotPanel.Layout.allCases {
            items.append(ActionSheetButtonItem(title: "\(layout.title) — \(layout.details)", action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var settings = $0; settings.businessBotPinnedLayout = layout.rawValue; return settings }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet, nil)
    }
    arguments.selectReplyTimecodeMode = {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "Тайм-код в ответе на голосовое или кружок", parseMarkdown: false)]
        for mode in ShadowReplyTimecode.modes {
            items.append(ActionSheetButtonItem(title: ShadowReplyTimecode.modeTitle(mode), action: { [weak sheet] in
                sheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var settings = $0; settings.replyTimecodeMode = mode; return settings }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet, nil)
    }
    arguments.updatePreferUsernameForBots = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.preferUsernameForBots = value; return s }
    }
    arguments.updatePreferUsernameForNonContacts = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.preferUsernameForNonContacts = value; return s }
    }
    return controller
}

// Retained delegate for the banner photo picker: returns the picked image (or
// nil on cancel) and always dismisses the picker.
final class BannerImagePickerDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let completion: (UIImage?) -> Void
    // Self-retain cycle held only for the picker's lifetime (see retainSelf()).
    private var selfReference: BannerImagePickerDelegate?

    init(completion: @escaping (UIImage?) -> Void) {
        self.completion = completion
    }

    // Keep this delegate alive (UIImagePickerController's delegate is weak) until
    // the picker finishes or is cancelled.
    func retainSelf() {
        self.selfReference = self
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
        picker.dismiss(animated: true)
        self.completion(image)
        self.selfReference = nil
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        self.completion(nil)
        self.selfReference = nil
    }
}

private final class AyuSpyArguments {
    let updateKeepDeleted: (Bool) -> Void
    let updateKeepDeletedSecretChats: (Bool) -> Void
    let updateSaveEditHistory: (Bool) -> Void
    let updateShowEditComparisonAction: (Bool) -> Void
    let updateKeepSelfDestructMedia: (Bool) -> Void
    let updateAllowSaveRestrictedContent: (Bool) -> Void
    let updateAskBeforeStoryView: (Bool) -> Void
    let updateSaveDestructingMedia: (Bool) -> Void
    let updateSaveAllIncomingMedia: (Bool) -> Void
    let selectAttachmentSizeLimit: () -> Void
    let selectAttachmentAge: () -> Void
    let updateKeepPinned: (Bool) -> Void
    let updateKeepChannels: (Bool) -> Void
    let updateKeepBots: (Bool) -> Void
    let openForkStorage: () -> Void
    var selectEditHistoryRetention: () -> Void = {}
    var updateOnlineHistory: (Bool) -> Void = { _ in }
    var updateActivityOnline: (Bool) -> Void = { _ in }
    var selectActivityOnlineDuration: () -> Void = { }
    var updateSaveViewedStories: (Bool) -> Void = { _ in }
    var openSavedStories: () -> Void = {}
    var updateSpyExcludeBots: (Bool) -> Void = { _ in }
    var updateSpyExcludeChannels: (Bool) -> Void = { _ in }
    var updateSpyExcludeGroups: (Bool) -> Void = { _ in }
    var updateOnlineHistorySelectedOnly: (Bool) -> Void = { _ in }
    var openOnlineHistoryChats: () -> Void = {}
    var openSpyExclusions: () -> Void = {}

    init(
        updateKeepDeleted: @escaping (Bool) -> Void,
        updateKeepDeletedSecretChats: @escaping (Bool) -> Void,
        updateSaveEditHistory: @escaping (Bool) -> Void,
        updateShowEditComparisonAction: @escaping (Bool) -> Void,
        updateKeepSelfDestructMedia: @escaping (Bool) -> Void,
        updateAllowSaveRestrictedContent: @escaping (Bool) -> Void,
        updateAskBeforeStoryView: @escaping (Bool) -> Void,
        updateSaveDestructingMedia: @escaping (Bool) -> Void,
        updateSaveAllIncomingMedia: @escaping (Bool) -> Void,
        selectAttachmentSizeLimit: @escaping () -> Void,
        selectAttachmentAge: @escaping () -> Void,
        updateKeepPinned: @escaping (Bool) -> Void,
        updateKeepChannels: @escaping (Bool) -> Void,
        updateKeepBots: @escaping (Bool) -> Void,
        openForkStorage: @escaping () -> Void
    ) {
        self.updateKeepDeleted = updateKeepDeleted
        self.updateKeepDeletedSecretChats = updateKeepDeletedSecretChats
        self.updateSaveEditHistory = updateSaveEditHistory
        self.updateShowEditComparisonAction = updateShowEditComparisonAction
        self.updateKeepSelfDestructMedia = updateKeepSelfDestructMedia
        self.updateAllowSaveRestrictedContent = updateAllowSaveRestrictedContent
        self.updateAskBeforeStoryView = updateAskBeforeStoryView
        self.updateSaveDestructingMedia = updateSaveDestructingMedia
        self.updateSaveAllIncomingMedia = updateSaveAllIncomingMedia
        self.selectAttachmentSizeLimit = selectAttachmentSizeLimit
        self.selectAttachmentAge = selectAttachmentAge
        self.updateKeepPinned = updateKeepPinned
        self.updateKeepChannels = updateKeepChannels
        self.updateKeepBots = updateKeepBots
        self.openForkStorage = openForkStorage
    }
}

private enum AyuSpySection: Int32 {
    case deleted
    case edits
    case exclusions
    case restricted
    case storyPrompt
    case savedMedia
    case onlineHistory
    case stories
}

private enum AyuSpyEntry: ItemListNodeEntry {
    case deletedHeader
    case keepDeleted(Bool)
    case keepDeletedSecretChats(Bool)
    case keepSelfDestructMedia(Bool)
    case deletedFooter

    case editsHeader
    case saveEditHistory(Bool)
    case showEditComparisonAction(Bool)
    case editsFooter

    case exclusionsHeader
    case spyExcludeBots(Bool)
    case spyExcludeChannels(Bool)
    case spyExcludeGroups(Bool)
    case spyExcludedChats(Int)
    case exclusionsFooter

    case restrictedHeader
    case allowSaveRestrictedContent(Bool)
    case restrictedFooter

    case storyPromptHeader
    case askBeforeStoryView(Bool)
    case storyPromptFooter

    case savedMediaHeader
    case saveDestructingMedia(Bool)
    case saveAllIncomingMedia(Bool)
    case attachmentSizeLimit(Int64)
    case attachmentAge(Int32)
    case editHistoryRetention(Int32)
    case keepPinned(Bool)
    case keepChannels(Bool)
    case keepBots(Bool)
    case forkStorage
    case savedMediaFooter

    case onlineHistoryHeader
    case onlineHistory(Bool)
    case onlineHistorySelectedOnly(Bool)
    case onlineHistoryChats(Int)
    case activityOnline(Bool)
    case activityOnlineDuration(Int32)
    case onlineHistoryFooter

    case storiesHeader
    case saveViewedStories(Bool)
    case openSavedStories
    case storiesFooter

    var section: ItemListSectionId {
        switch self {
        case .deletedHeader, .keepDeleted, .keepDeletedSecretChats, .keepSelfDestructMedia, .deletedFooter:
            return AyuSpySection.deleted.rawValue
        case .editsHeader, .saveEditHistory, .showEditComparisonAction, .editsFooter:
            return AyuSpySection.edits.rawValue
        case .exclusionsHeader, .spyExcludeBots, .spyExcludeChannels, .spyExcludeGroups, .spyExcludedChats, .exclusionsFooter:
            return AyuSpySection.exclusions.rawValue
        case .restrictedHeader, .allowSaveRestrictedContent, .restrictedFooter:
            return AyuSpySection.restricted.rawValue
        case .storyPromptHeader, .askBeforeStoryView, .storyPromptFooter:
            return AyuSpySection.storyPrompt.rawValue
        case .savedMediaHeader, .saveDestructingMedia, .saveAllIncomingMedia, .attachmentSizeLimit, .attachmentAge, .editHistoryRetention, .keepPinned, .keepChannels, .keepBots, .forkStorage, .savedMediaFooter:
            return AyuSpySection.savedMedia.rawValue
        case .onlineHistoryHeader, .onlineHistory, .onlineHistorySelectedOnly, .onlineHistoryChats, .activityOnline, .activityOnlineDuration, .onlineHistoryFooter:
            return AyuSpySection.onlineHistory.rawValue
        case .storiesHeader, .saveViewedStories, .openSavedStories, .storiesFooter:
            return AyuSpySection.stories.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .deletedHeader: return 0
        case .keepDeleted: return 1
        case .keepDeletedSecretChats: return 2
        case .keepSelfDestructMedia: return 3
        case .deletedFooter: return 4
        case .editsHeader: return 5
        case .saveEditHistory: return 6
        case .showEditComparisonAction: return 7
        case .editsFooter: return 8
        case .restrictedHeader: return 9
        case .allowSaveRestrictedContent: return 10
        case .restrictedFooter: return 11
        case .storyPromptHeader: return 12
        case .askBeforeStoryView: return 13
        case .storyPromptFooter: return 14
        case .savedMediaHeader: return 15
        case .saveDestructingMedia: return 16
        case .saveAllIncomingMedia: return 17
        case .attachmentSizeLimit: return 18
        case .attachmentAge: return 19
        case .keepPinned: return 20
        case .keepChannels: return 21
        case .keepBots: return 22
        case .forkStorage: return 23
        case .savedMediaFooter: return 24
        case .onlineHistoryHeader: return 25
        case .onlineHistory: return 26
        case .onlineHistoryFooter: return 27
        case .storiesHeader: return 28
        case .saveViewedStories: return 29
        case .openSavedStories: return 30
        case .storiesFooter: return 31
        case .exclusionsHeader: return 32
        case .spyExcludeBots: return 33
        case .spyExcludedChats: return 34
        case .exclusionsFooter: return 35
        case .spyExcludeChannels: return 36
        case .spyExcludeGroups: return 37
        case .onlineHistorySelectedOnly: return 38
        case .onlineHistoryChats: return 39
        case .editHistoryRetention: return 40
        case .activityOnline: return 41
        case .activityOnlineDuration: return 42
        }
    }

    // Rows added after a section shipped take their place on screen from here,
    // since their stableIds come after the section's footer.
    private var sortIndex: Double {
        switch self {
        case .spyExcludeChannels: return 33.1
        case .spyExcludeGroups: return 33.2
        case .onlineHistorySelectedOnly: return 26.1
        case .onlineHistoryChats: return 26.2
        case .activityOnline: return 26.3
        case .activityOnlineDuration: return 26.4
        case .editHistoryRetention: return 19.1
        default: return Double(self.stableId)
        }
    }

    // stableId is also the setting link's entryId, so rows added later get new
    // ids and the order goes by section first, then by sortIndex.
    static func <(lhs: AyuSpyEntry, rhs: AyuSpyEntry) -> Bool {
        if lhs.section != rhs.section {
            return lhs.section < rhs.section
        }
        return lhs.sortIndex < rhs.sortIndex
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuSpyArguments
        switch self {
        case .storiesHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИСТОРИИ", sectionId: self.section)
        case let .saveViewedStories(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять просмотренные истории", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSaveViewedStories(value)
            })
        case .openSavedStories:
            return ItemListDisclosureItem(presentationData: presentationData, title: "Сохранённые истории", label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openSavedStories()
            })
        case .storiesFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Каждая история, которую вы открыли, копируется на устройство и остаётся доступной, даже если автор её удалил или она истекла. Сохраняется только то, что вы сами посмотрели."), sectionId: self.section)
        case .onlineHistoryHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИСТОРИЯ «В СЕТИ»", sectionId: self.section)
        case let .onlineHistory(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Записывать, когда контакты в сети", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateOnlineHistory(value)
            })
        case let .onlineHistorySelectedOnly(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Только выбранные чаты", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateOnlineHistorySelectedOnly(value)
            })
        case let .onlineHistoryChats(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Выбранные чаты", label: count == 0 ? "" : "\(count)", sectionId: self.section, style: .blocks, action: {
                arguments.openOnlineHistoryChats()
            })
        case let .activityOnline(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "В сети по активности", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateActivityOnline(value)
            })
        case let .activityOnlineDuration(value):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Сколько держать «в сети»", label: ShadowActivityOnline.title(value), sectionId: self.section, style: .blocks, action: {
                arguments.selectActivityOnlineDuration()
            })
        case .onlineHistoryFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Shadow запоминает входы и выходы контактов из обновлений статуса, которые Telegram и так присылает, и хранит их 30 дней только на этом устройстве. Смотреть — в профиле контакта: «История в сети». Если контакт скрыл время захода, записываются только моменты, когда приложение видело его онлайн.\n\n«Только выбранные чаты» — записывать не всех контактов, а только людей из списка «Выбранные чаты»; их можно выбрать и не из контактов.\n\n«В сети по активности» — у того, кто скрыл время захода («был(а) недавно»), загорается «в сети» и зелёная точка в списке чатов, когда он пишет вам или в общем чате, читает ваше сообщение, печатает или записывает голосовое. Настоящий онлайн таких людей Telegram не присылает, поэтому после последнего действия точка держится выбранное время; пока человек печатает или записывает, она не гаснет. Без переключателя Telegram показывает это 30 секунд и только в шапке чата. Отложенные сообщения не считаются."), sectionId: self.section)
        case .deletedHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "УДАЛЁННЫЕ СООБЩЕНИЯ", sectionId: self.section)
        case let .keepDeleted(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять удалённые", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepDeleted(value)
            })
        case let .keepDeletedSecretChats(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять удалённые в секретных чатах", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepDeletedSecretChats(value)
            })
        case let .keepSelfDestructMedia(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять «одноразовые»", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepSelfDestructMedia(value)
            })
        case .deletedFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("«Сохранять удалённые» работает в обычных облачных чатах. Для секретных чатов используется отдельный переключатель: он сохраняет входящие сообщения, подписи и уже загруженные медиа только на этом устройстве, удерживает их при удалении собеседником и при очистке истории, а также показывает их в архиве Shadow. Уже удалённое до включения восстановить нельзя.\n\n«Сохранять одноразовые» оставляет view-once / самоуничтожающиеся медиа облачных чатов доступными после просмотра. В секретных чатах одноразовые медиа сохраняются отдельной настройкой секретных чатов."), sectionId: self.section)
        case .editsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИСТОРИЯ ИЗМЕНЕНИЙ", sectionId: self.section)
        case let .saveEditHistory(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять историю правок", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSaveEditHistory(value)
            })
        case let .showEditComparisonAction(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Показывать «Сравнить правки»", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateShowEditComparisonAction(value)
            })
        case .editsFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("При каждом изменении сообщения сохраняется предыдущая версия — старый текст, подписи и медиа. «История изменений» остаётся в контекстном меню. Включите отдельный переключатель, если хотите также видеть кнопку сравнения добавленного и удалённого текста."), sectionId: self.section)
        case .exclusionsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИСКЛЮЧЕНИЯ", sectionId: self.section)
        case let .spyExcludeBots(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Исключить ботов", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpyExcludeBots(value)
            })
        case let .spyExcludeChannels(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Исключить каналы", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpyExcludeChannels(value)
            })
        case let .spyExcludeGroups(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Исключить группы", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpyExcludeGroups(value)
            })
        case let .spyExcludedChats(count):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Исключённые чаты", label: count == 0 ? "" : "\(count)", sectionId: self.section, style: .blocks, action: {
                arguments.openSpyExclusions()
            })
        case .exclusionsFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Для этих чатов не сохраняются удалённые сообщения, история правок и входящие медиа — например, для канала, который правит посты каждую секунду. «Исключить ботов» — то же для сообщений от ботов. «Исключить каналы» и «Исключить группы» не сохраняют удалённое и правки во всех каналах или во всех группах сразу. Уже сохранённое остаётся."), sectionId: self.section)
        case .restrictedHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ЗАЩИЩЁННЫЙ КОНТЕНТ", sectionId: self.section)
        case let .allowSaveRestrictedContent(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Разрешить сохранение", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateAllowSaveRestrictedContent(value)
            })
        case .restrictedFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Снимает защиту от копирования: разрешает копировать, пересылать и сохранять в защищённых чатах, приватных каналах и личных чатах с запретом сохранения. Истории с запретом пересылки тоже можно сохранить в галерею (без Premium) и снять скриншотом."), sectionId: self.section)
        case .storyPromptHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ИСТОРИИ", sectionId: self.section)
        case let .askBeforeStoryView(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Спросить перед просмотром истории", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateAskBeforeStoryView(value)
            })
        case .storyPromptFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Если скрытие просмотров историй («Призрак») выключено, перед открытием чужой истории будет предложено включить его. Для собственных историй не спрашивается."), sectionId: self.section)
        case .savedMediaHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "СОХРАНЁННЫЕ ВЛОЖЕНИЯ", sectionId: self.section)
        case let .saveDestructingMedia(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять самоуничтожающиеся", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSaveDestructingMedia(value)
            })
        case let .saveAllIncomingMedia(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Сохранять все входящие медиа", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSaveAllIncomingMedia(value)
            })
        case let .attachmentSizeLimit(value):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Лимит размера", label: attachmentSizeLabel(value), sectionId: self.section, style: .blocks, action: {
                arguments.selectAttachmentSizeLimit()
            })
        case let .attachmentAge(value):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Срок хранения", label: attachmentAgeLabel(value), sectionId: self.section, style: .blocks, action: {
                arguments.selectAttachmentAge()
            })
        case let .editHistoryRetention(value):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Срок хранения правок", label: ShadowEditHistoryRetention.title(value), sectionId: self.section, style: .blocks, action: {
                arguments.selectEditHistoryRetention()
            })
        case let .keepPinned(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не очищать закреплённые", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepPinned(value)
            })
        case let .keepChannels(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не очищать каналы", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepChannels(value)
            })
        case let .keepBots(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не очищать ботов", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateKeepBots(value)
            })
        case .forkStorage:
            return ItemListDisclosureItem(presentationData: presentationData, title: "Хранилище и размер папки", label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openForkStorage()
            })
        case .savedMediaFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Приватная локальная копия медиа, которая переживает удаление. «Сохранять самоуничтожающиеся» копирует view-once / TTL-медиа до их исчезновения (и не уведомляет отправителя). «Сохранять все входящие медиа» сохраняет каждое входящее фото, видео, документ, голосовое и кружок — независимо от «Сохранения в галерею» и защиты от копирования.\n\nАвтоочистка работает по двум независимым лимитам, их можно использовать вместе: «Лимит размера» удаляет самые старые файлы при превышении общего размера папки; «Срок хранения» удаляет вложения старше выбранного срока, а также сами сохранённые удалённые сообщения, помеченные корзиной раньше этого срока. «Срок хранения правок» отдельно убирает старые версии отредактированных сообщений: по умолчанию тот же срок, что и у удалённых, но можно выбрать свой или не удалять никогда. При очистке всегда удаляются самые старые файлы. Отмеченное «Не очищать» (закреплённые, каналы, боты) не удаляется автоочисткой. «Хранилище и размер папки» показывает занятое место по чатам."), sectionId: self.section)
        }
    }
}

private func ayuSpyEntries(settings: AyuGramSettings) -> [AyuSpyEntry] {
    var entries: [AyuSpyEntry] = []

    entries.append(.deletedHeader)
    entries.append(.keepDeleted(settings.keepDeletedMessages))
    entries.append(.keepDeletedSecretChats(settings.keepDeletedSecretChatMessages))
    entries.append(.keepSelfDestructMedia(settings.keepSelfDestructMedia))
    entries.append(.deletedFooter)

    entries.append(.editsHeader)
    entries.append(.saveEditHistory(settings.saveEditHistory))
    entries.append(.showEditComparisonAction(settings.showEditComparisonAction))
    entries.append(.editsFooter)

    entries.append(.exclusionsHeader)
    entries.append(.spyExcludeBots(settings.spyExcludeBots))
    entries.append(.spyExcludeChannels(settings.spyExcludeChannels))
    entries.append(.spyExcludeGroups(settings.spyExcludeGroups))
    entries.append(.spyExcludedChats(settings.spyExcludedPeerIds.count))
    entries.append(.exclusionsFooter)

    entries.append(.restrictedHeader)
    entries.append(.allowSaveRestrictedContent(settings.allowSaveRestrictedContent))
    entries.append(.restrictedFooter)

    entries.append(.storyPromptHeader)
    entries.append(.askBeforeStoryView(settings.askBeforeStoryView))
    entries.append(.storyPromptFooter)

    entries.append(.savedMediaHeader)
    entries.append(.saveDestructingMedia(settings.saveDestructingMedia))
    entries.append(.saveAllIncomingMedia(settings.saveAllIncomingMedia))
    entries.append(.attachmentSizeLimit(settings.attachmentSizeLimit))
    entries.append(.attachmentAge(settings.mediaAutoCleanInterval))
    entries.append(.editHistoryRetention(settings.editHistoryRetention))
    entries.append(.keepPinned(settings.mediaAutoCleanKeepPinned))
    entries.append(.keepChannels(settings.mediaAutoCleanKeepChannels))
    entries.append(.keepBots(settings.mediaAutoCleanKeepBots))
    entries.append(.forkStorage)
    entries.append(.savedMediaFooter)

    entries.append(.onlineHistoryHeader)
    entries.append(.onlineHistory(settings.onlineHistory))
    if settings.onlineHistory {
        entries.append(.onlineHistorySelectedOnly(settings.onlineHistorySelectedOnly))
        if settings.onlineHistorySelectedOnly {
            entries.append(.onlineHistoryChats(settings.onlineHistoryPeerIds.count))
        }
    }
    entries.append(.activityOnline(settings.activityOnline))
    if settings.activityOnline {
        entries.append(.activityOnlineDuration(settings.activityOnlineDuration))
    }
    entries.append(.onlineHistoryFooter)

    entries.append(.storiesHeader)
    entries.append(.saveViewedStories(settings.saveViewedStories))
    entries.append(.openSavedStories)
    entries.append(.storiesFooter)

    return entries
}

func ayuSpyController(context: AccountContext, focus: ShadowSettingsSearchItem? = nil) -> ViewController {
    let linkRows = ShadowSettingsLinkRows()
    var focusedIndex: Int?
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?

    let arguments = AyuSpyArguments(
        updateKeepDeleted: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.keepDeletedMessages = value; return s }
        },
        updateKeepDeletedSecretChats: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.keepDeletedSecretChatMessages = value; return s }
        },
        updateSaveEditHistory: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.saveEditHistory = value; return s }
        },
        updateShowEditComparisonAction: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.showEditComparisonAction = value; return s }
        },
        updateKeepSelfDestructMedia: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.keepSelfDestructMedia = value; return s }
        },
        updateAllowSaveRestrictedContent: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.allowSaveRestrictedContent = value; return s }
        },
        updateAskBeforeStoryView: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.askBeforeStoryView = value; return s }
        },
        updateSaveDestructingMedia: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.saveDestructingMedia = value; return s }
        },
        updateSaveAllIncomingMedia: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.saveAllIncomingMedia = value; return s }
        },
        selectAttachmentSizeLimit: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            var items: [ActionSheetItem] = []
            for limit in attachmentSizeLimits {
                items.append(ActionSheetButtonItem(title: attachmentSizeLabel(limit), action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    ayuUpdateSettings(context: context) { var s = $0; s.attachmentSizeLimit = limit; return s }
                }))
            }
            actionSheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])
            ])
            presentControllerImpl?(actionSheet, nil)
        },
        selectAttachmentAge: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            var items: [ActionSheetItem] = []
            for interval in attachmentAgeIntervals {
                items.append(ActionSheetButtonItem(title: attachmentAgeLabel(interval), action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    ayuUpdateSettings(context: context) { var s = $0; s.mediaAutoCleanInterval = interval; return s }
                }))
            }
            actionSheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                        actionSheet?.dismissAnimated()
                    })
                ])
            ])
            presentControllerImpl?(actionSheet, nil)
        },
        updateKeepPinned: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.mediaAutoCleanKeepPinned = value; return s }
        },
        updateKeepChannels: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.mediaAutoCleanKeepChannels = value; return s }
        },
        updateKeepBots: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.mediaAutoCleanKeepBots = value; return s }
        },
        openForkStorage: {
            pushControllerImpl?(ayuForkStorageController(context: context))
        }
    )
    arguments.selectEditHistoryRetention = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        for choice in ShadowEditHistoryRetention.choices {
            items.append(ActionSheetButtonItem(title: ShadowEditHistoryRetention.title(choice), action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var s = $0; s.editHistoryRetention = choice; return s }
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        presentControllerImpl?(actionSheet, nil)
    }
    arguments.updateOnlineHistory = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.onlineHistory = value; return s }
    }
    arguments.updateActivityOnline = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.activityOnline = value; return s }
    }
    arguments.selectActivityOnlineDuration = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        for choice in ShadowActivityOnline.choices {
            items.append(ActionSheetButtonItem(title: ShadowActivityOnline.title(choice), action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var s = $0; s.activityOnlineDuration = choice; return s }
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        presentControllerImpl?(actionSheet, nil)
    }
    arguments.updateSaveViewedStories = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.saveViewedStories = value; return s }
    }
    arguments.openSavedStories = {
        pushControllerImpl?(shadowSavedStoriesController(context: context))
    }
    arguments.updateSpyExcludeBots = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.spyExcludeBots = value; return s }
    }
    arguments.openSpyExclusions = {
        pushControllerImpl?(shadowSpyExclusionsController(context: context))
    }
    arguments.updateSpyExcludeChannels = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.spyExcludeChannels = value; return s }
    }
    arguments.updateSpyExcludeGroups = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.spyExcludeGroups = value; return s }
    }
    arguments.updateOnlineHistorySelectedOnly = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.onlineHistorySelectedOnly = value; return s }
    }
    arguments.openOnlineHistoryChats = {
        pushControllerImpl?(shadowOnlineHistoryChatsController(context: context))
    }

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        ayuGramSettings(postbox: context.account.postbox)
    )
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Сохранение"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = ayuSpyEntries(settings: settings)
        linkRows.stableIds = entries.map { $0.stableId }
        focusedIndex = shadowSettingsFocusIndex(stableIds: entries.map { $0.stableId }, target: focus)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: shadowSettingsInitialScroll(index: focusedIndex), animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    shadowSettingsInstallLinkMenu(controller: controller, context: context, screen: "spy", rows: linkRows)
    if focus != nil {
        shadowSettingsInstallFocus(controller: controller, index: { focusedIndex }, color: shadowSettingsPulseColor(context.sharedContext.currentPresentationData.with { $0 }.theme))
    }
    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}

// MARK: - Призрак

private final class AyuGhostArguments {
    let updateGhostMode: (Bool) -> Void
    let selectAccountMode: () -> Void
    let updateHideOnline: (Bool) -> Void
    let updateHideTyping: (Bool) -> Void
    let updateHideReadReceipts: (Bool) -> Void
    let updateHideStoryViews: (Bool) -> Void
    let updateOfferGhostBeforeStories: (Bool) -> Void
    let updateSendViaScheduled: (Bool) -> Void
    let updateSendWithoutOnline: (Bool) -> Void
    var updateSilentSend: (Bool) -> Void = { _ in }
    var selectSilentSendMode: () -> Void = {}
    var pickSilentSendTime: (Bool) -> Void = { _ in }

    init(
        updateGhostMode: @escaping (Bool) -> Void,
        selectAccountMode: @escaping () -> Void,
        updateHideOnline: @escaping (Bool) -> Void,
        updateHideTyping: @escaping (Bool) -> Void,
        updateHideReadReceipts: @escaping (Bool) -> Void,
        updateHideStoryViews: @escaping (Bool) -> Void,
        updateOfferGhostBeforeStories: @escaping (Bool) -> Void,
        updateSendViaScheduled: @escaping (Bool) -> Void,
        updateSendWithoutOnline: @escaping (Bool) -> Void
    ) {
        self.updateGhostMode = updateGhostMode
        self.selectAccountMode = selectAccountMode
        self.updateHideOnline = updateHideOnline
        self.updateHideTyping = updateHideTyping
        self.updateHideReadReceipts = updateHideReadReceipts
        self.updateHideStoryViews = updateHideStoryViews
        self.updateOfferGhostBeforeStories = updateOfferGhostBeforeStories
        self.updateSendViaScheduled = updateSendViaScheduled
        self.updateSendWithoutOnline = updateSendWithoutOnline
    }
}

private enum AyuGhostSection: Int32 {
    case ghost
    case sending
    case silent
}

private enum AyuGhostEntry: ItemListNodeEntry {
    case ghostHeader
    case ghostMode(Bool)
    case accountMode(ShadowGhostAccountMode)
    case hideOnline(Bool)
    case hideTyping(Bool)
    case hideReadReceipts(Bool)
    case hideStoryViews(Bool)
    case offerGhostBeforeStories(Bool)
    case ghostFooter

    case sendingHeader
    case sendViaScheduled(Bool)
    case sendWithoutOnline(Bool)
    case sendingFooter

    case silentHeader
    case silentSend(Bool)
    case silentSendMode(Int32)
    case silentSendFrom(Int32)
    case silentSendTo(Int32)
    case silentFooter

    var section: ItemListSectionId {
        switch self {
        case .ghostHeader, .ghostMode, .accountMode, .hideOnline, .hideTyping, .hideReadReceipts, .hideStoryViews, .offerGhostBeforeStories, .ghostFooter:
            return AyuGhostSection.ghost.rawValue
        case .sendingHeader, .sendViaScheduled, .sendWithoutOnline, .sendingFooter:
            return AyuGhostSection.sending.rawValue
        case .silentHeader, .silentSend, .silentSendMode, .silentSendFrom, .silentSendTo, .silentFooter:
            return AyuGhostSection.silent.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .ghostHeader: return 0
        case .ghostMode: return 1
        case .accountMode: return 11
        case .hideOnline: return 2
        case .hideTyping: return 3
        case .hideReadReceipts: return 4
        case .hideStoryViews: return 5
        case .ghostFooter: return 6
        case .sendingHeader: return 7
        case .sendViaScheduled: return 8
        case .sendWithoutOnline: return 9
        case .sendingFooter: return 10
        case .offerGhostBeforeStories: return 12
        case .silentHeader: return 13
        case .silentSend: return 14
        case .silentSendMode: return 15
        case .silentSendFrom: return 16
        case .silentSendTo: return 17
        case .silentFooter: return 18
        }
    }

    // Display order; stable ids of later-added rows do not follow it.
    private var sortKey: Double {
        switch self {
        case .accountMode: return 1.5
        case .offerGhostBeforeStories: return 5.5
        default: return Double(self.stableId)
        }
    }

    static func <(lhs: AyuGhostEntry, rhs: AyuGhostEntry) -> Bool {
        return lhs.sortKey < rhs.sortKey
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuGhostArguments
        switch self {
        case .ghostHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "РЕЖИМ ПРИЗРАКА", sectionId: self.section)
        case let .ghostMode(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Режим призрака", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateGhostMode(value)
            })
        case let .accountMode(value):
            let label: String
            switch value {
            case .manual: label = "Вручную"
            case .alwaysOn: label = "Всегда включён"
            case .alwaysOff: label = "Всегда выключен"
            case .followPrevious: label = "Как в предыдущем аккаунте"
            }
            return ItemListDisclosureItem(presentationData: presentationData, title: "Для этого аккаунта", label: label, sectionId: self.section, style: .blocks, action: {
                arguments.selectAccountMode()
            })
        case let .hideOnline(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не показывать онлайн", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideOnline(value)
            })
        case let .hideTyping(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не показывать набор текста", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideTyping(value)
            })
        case let .hideReadReceipts(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Не отправлять прочтения", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideReadReceipts(value)
            })
        case let .hideStoryViews(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Скрывать просмотры историй", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateHideStoryViews(value)
            })
        case let .offerGhostBeforeStories(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Предлагать призрак перед историями", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateOfferGhostBeforeStories(value)
            })
        case .ghostFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("«Предлагать призрак перед историями»: если призрак выключен, перед чужой историей спросит, включить ли его.\n\n«Режим призрака» — главный переключатель. Пока он выключен, ни один из переключателей ниже не действует, даже если включён — онлайн, прочтения, набор текста, запись, загрузка и просмотры историй сообщаются как обычно. Включите «Режим призрака», чтобы переключатели ниже вступили в силу.\n\n«Не отправлять прочтения» не даёт чтению чата отмечать вас онлайн — вы остаётесь офлайн даже после открытия сообщений — и скрывает галочки прочтения от отправителя (счётчики непрочитанного при этом обнуляются локально). «Скрывать просмотры историй» убирает вас из списка зрителей. Чужой статус вы продолжаете видеть как обычно."), sectionId: self.section)
        case .sendingHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ОТЛОЖЕННАЯ ОТПРАВКА", sectionId: self.section)
        case let .sendViaScheduled(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Отправлять через отложенные сообщения", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSendViaScheduled(value)
            })
        case let .sendWithoutOnline(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Отправлять без появления онлайн", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSendWithoutOnline(value)
            })
        case .sendingFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Помогает отправлять сообщения, не появляясь онлайн.\n\nРаботает только при включённом режиме призрака. «Отправлять через отложенные сообщения» отправляет сообщения как запланированные (schedule_date): текст — с задержкой 12 секунд, медиа (фото, видео, документы, голосовые, видеосообщения) — с динамической задержкой. Сервер публикует их позже и не отмечает вас онлайн в момент отправки. «Отправлять без появления онлайн» дополнительно сразу переустанавливает статус «офлайн» после отправки."), sectionId: self.section)
        case .silentHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ТИХАЯ ОТПРАВКА", sectionId: self.section)
        case let .silentSend(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Тихая отправка по умолчанию", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSilentSend(value)
            })
        case let .silentSendMode(mode):
            return ItemListDisclosureItem(presentationData: presentationData, title: "Когда", label: ShadowSilentSend.modeTitle(mode), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.selectSilentSendMode()
            })
        case let .silentSendFrom(minute):
            return ItemListDisclosureItem(presentationData: presentationData, title: "С", label: ShadowSilentSend.clock(minute), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.pickSilentSendTime(true)
            })
        case let .silentSendTo(minute):
            return ItemListDisclosureItem(presentationData: presentationData, title: "До", label: ShadowSilentSend.clock(minute), labelStyle: .detailText, sectionId: self.section, style: .blocks, action: {
                arguments.pickSilentSendTime(false)
            })
        case .silentFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Сообщения уходят без звука у получателя, как «Отправить без звука» при зажатии кнопки, только сами. «По расписанию» — лишь в выбранные часы (время этого телефона), например с 0:00 до 7:00 или с 23:00 до 8:00. Работает и при выключенном режиме призрака."), sectionId: self.section)
        }
    }
}

private func ayuGhostEntries(settings: AyuGramSettings) -> [AyuGhostEntry] {
    var entries: [AyuGhostEntry] = [
        .ghostHeader,
        .ghostMode(settings.ghostMode),
        .accountMode(settings.ghostAccountMode),
        .hideOnline(settings.hideOnlineStatus),
        .hideTyping(settings.hideTyping),
        .hideReadReceipts(settings.hideReadReceipts),
        .hideStoryViews(settings.hideStoryViews),
        .offerGhostBeforeStories(settings.offerGhostBeforeStories),
        .ghostFooter,
        .sendingHeader,
        .sendViaScheduled(settings.sendViaScheduled),
        .sendWithoutOnline(settings.sendWithoutOnline),
        .sendingFooter
    ]
    entries.append(contentsOf: shadowSilentSendEntries(settings: settings))
    return entries
}

private func shadowSilentSendEntries(settings: AyuGramSettings) -> [AyuGhostEntry] {
    var entries: [AyuGhostEntry] = [.silentHeader, .silentSend(settings.silentSend)]
    if settings.silentSend {
        entries.append(.silentSendMode(settings.silentSendMode))
        if settings.silentSendMode == ShadowSilentSend.modeSchedule {
            entries.append(.silentSendFrom(settings.silentSendFrom))
            entries.append(.silentSendTo(settings.silentSendTo))
        }
    }
    entries.append(.silentFooter)
    return entries
}

public func ayuGhostController(context: AccountContext) -> ViewController {
    return ayuGhostController(context: context, focus: nil)
}

private func ayuGhostController(context: AccountContext, focus: ShadowSettingsSearchItem?) -> ViewController {
    let linkRows = ShadowSettingsLinkRows()
    var focusedIndex: Int?
    var presentControllerImpl: ((ViewController, ViewControllerPresentationArguments?) -> Void)?
    let arguments = AyuGhostArguments(
        updateGhostMode: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.ghostMode = value; s.ghostAccountMode = .manual; return s }
        },
        selectAccountMode: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let actionSheet = ActionSheetController(presentationData: presentationData)
            let choices: [(String, ShadowGhostAccountMode)] = [
                ("Вручную", .manual),
                ("Всегда включён", .alwaysOn),
                ("Всегда выключен", .alwaysOff),
                ("Как в предыдущем аккаунте", .followPrevious)
            ]
            let items: [ActionSheetItem] = choices.map { title, mode in
                ActionSheetButtonItem(title: title, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    ayuUpdateSettings(context: context) { var s = $0; s.ghostAccountMode = mode; if mode == .alwaysOn { s.ghostMode = true }; if mode == .alwaysOff { s.ghostMode = false }; return s }
                })
            }
            actionSheet.setItemGroups([ActionSheetItemGroup(items: items)])
            presentControllerImpl?(actionSheet, nil)
        },
        updateHideOnline: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideOnlineStatus = value; return s }
        },
        updateHideTyping: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideTyping = value; return s }
        },
        updateHideReadReceipts: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideReadReceipts = value; return s }
        },
        updateHideStoryViews: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.hideStoryViews = value; return s }
        },
        updateOfferGhostBeforeStories: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.offerGhostBeforeStories = value; return s }
        },
        updateSendViaScheduled: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.sendViaScheduled = value; return s }
        },
        updateSendWithoutOnline: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.sendWithoutOnline = value; return s }
        }
    )

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        ayuGramSettings(postbox: context.account.postbox)
    )
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Призрак"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = ayuGhostEntries(settings: settings)
        linkRows.stableIds = entries.map { $0.stableId }
        focusedIndex = shadowSettingsFocusIndex(stableIds: entries.map { $0.stableId }, target: focus)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: shadowSettingsInitialScroll(index: focusedIndex), animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    shadowSettingsInstallLinkMenu(controller: controller, context: context, screen: "ghost", rows: linkRows)
    presentControllerImpl = { [weak controller] c, a in
        controller?.present(c, in: .window(.root), with: a)
    }
    arguments.updateSilentSend = { value in
        ayuUpdateSettings(context: context) { var s = $0; s.silentSend = value; return s }
    }
    arguments.selectSilentSendMode = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: "Когда отправлять без звука", parseMarkdown: false)]
        for mode in ShadowSilentSend.modes {
            items.append(ActionSheetButtonItem(title: ShadowSilentSend.modeTitle(mode), action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                ayuUpdateSettings(context: context) { var s = $0; s.silentSendMode = mode; return s }
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in actionSheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(actionSheet, nil)
    }
    arguments.pickSilentSendTime = { [weak controller] isFrom in
        let current = ayuGramSettingsCurrent
        let minute = isFrom ? current.silentSendFrom : current.silentSendTo
        let picker = ShadowTimePickerController(title: isFrom ? "Тихо с" : "Тихо до", minute: minute, completion: { minute in
            ayuUpdateSettings(context: context) { var s = $0; if isFrom { s.silentSendFrom = minute } else { s.silentSendTo = minute }; return s }
        })
        controller?.view.window?.rootViewController?.present(picker, animated: true)
    }
    if focus != nil {
        shadowSettingsInstallFocus(controller: controller, index: { focusedIndex }, color: shadowSettingsPulseColor(context.sharedContext.currentPresentationData.with { $0 }.theme))
    }
    return controller
}

// MARK: - Разное (visual profile spoofing for screenshots)

private enum AyuMiscSection: Int32 {
    case profileSpoof
}

private enum AyuMiscEntryTag: ItemListItemTag {
    case spoofId
    case spoofDc
    case spoofPhone

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? AyuMiscEntryTag, other == self {
            return true
        }
        return false
    }
}

private enum AyuMiscEntry: ItemListNodeEntry {
    case spoofHeader
    case spoofIdToggle(Bool)
    case spoofIdInput(String)
    case spoofDcToggle(Bool)
    case spoofDcInput(String)
    case spoofPhoneToggle(Bool)
    case spoofPhoneInput(String)
    case spoofFooter

    var section: ItemListSectionId {
        return AyuMiscSection.profileSpoof.rawValue
    }

    var stableId: Int32 {
        switch self {
        case .spoofHeader: return 0
        case .spoofIdToggle: return 1
        case .spoofIdInput: return 2
        case .spoofDcToggle: return 3
        case .spoofDcInput: return 4
        case .spoofPhoneToggle: return 5
        case .spoofPhoneInput: return 6
        case .spoofFooter: return 7
        }
    }

    static func <(lhs: AyuMiscEntry, rhs: AyuMiscEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuMiscArguments
        switch self {
        case .spoofHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ВИЗУАЛЬНАЯ ПОДМЕНА ПРОФИЛЯ", sectionId: self.section)
        case let .spoofIdToggle(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Подменить ID", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpoofIdEnabled(value)
            })
        case let .spoofIdInput(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: "ID", textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "Например: 2016", type: .number, clearType: .always, tag: AyuMiscEntryTag.spoofId, sectionId: self.section, textUpdated: { updatedText in
                arguments.updateSpoofIdValue(updatedText)
            }, shouldUpdateText: { text in
                return text.allSatisfy { $0.isNumber }
            }, action: {})
        case let .spoofDcToggle(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Подменить DC", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpoofDcEnabled(value)
            })
        case let .spoofDcInput(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: "DC", textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "Например: 5", type: .regular(capitalization: false, autocorrection: false), clearType: .always, tag: AyuMiscEntryTag.spoofDc, sectionId: self.section, textUpdated: { updatedText in
                arguments.updateSpoofDcValue(updatedText)
            }, action: {})
        case let .spoofPhoneToggle(value):
            return ItemListSwitchItem(presentationData: presentationData, title: "Подменить номер", value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateSpoofPhoneEnabled(value)
            })
        case let .spoofPhoneInput(value):
            return ItemListSingleLineInputItem(presentationData: presentationData, title: NSAttributedString(string: "Номер", textColor: presentationData.theme.list.itemPrimaryTextColor), text: value, placeholder: "Только цифры, без +", type: .number, clearType: .always, tag: AyuMiscEntryTag.spoofPhone, sectionId: self.section, textUpdated: { updatedText in
                arguments.updateSpoofPhoneValue(updatedText)
            }, shouldUpdateText: { text in
                return text.allSatisfy { $0.isNumber }
            }, action: {})
        case .spoofFooter:
            return ItemListTextItem(presentationData: presentationData, text: .plain("Работает только визуально в интерфейсе Shadow и предназначено для скриншотов. Реальные данные аккаунта, номер телефона и то, что отправляется на сервер, не меняются. Если поле пустое, показываются реальные данные."), sectionId: self.section)
        }
    }
}

private final class AyuMiscArguments {
    let updateSpoofIdEnabled: (Bool) -> Void
    let updateSpoofIdValue: (String) -> Void
    let updateSpoofDcEnabled: (Bool) -> Void
    let updateSpoofDcValue: (String) -> Void
    let updateSpoofPhoneEnabled: (Bool) -> Void
    let updateSpoofPhoneValue: (String) -> Void

    init(
        updateSpoofIdEnabled: @escaping (Bool) -> Void,
        updateSpoofIdValue: @escaping (String) -> Void,
        updateSpoofDcEnabled: @escaping (Bool) -> Void,
        updateSpoofDcValue: @escaping (String) -> Void,
        updateSpoofPhoneEnabled: @escaping (Bool) -> Void,
        updateSpoofPhoneValue: @escaping (String) -> Void
    ) {
        self.updateSpoofIdEnabled = updateSpoofIdEnabled
        self.updateSpoofIdValue = updateSpoofIdValue
        self.updateSpoofDcEnabled = updateSpoofDcEnabled
        self.updateSpoofDcValue = updateSpoofDcValue
        self.updateSpoofPhoneEnabled = updateSpoofPhoneEnabled
        self.updateSpoofPhoneValue = updateSpoofPhoneValue
    }
}

private func ayuMiscEntries(settings: AyuGramSettings) -> [AyuMiscEntry] {
    var entries: [AyuMiscEntry] = []
    entries.append(.spoofHeader)
    entries.append(.spoofIdToggle(settings.spoofProfileIdEnabled))
    if settings.spoofProfileIdEnabled {
        entries.append(.spoofIdInput(settings.spoofProfileIdValue))
    }
    entries.append(.spoofDcToggle(settings.spoofProfileDcEnabled))
    if settings.spoofProfileDcEnabled {
        entries.append(.spoofDcInput(settings.spoofProfileDcValue))
    }
    entries.append(.spoofPhoneToggle(settings.spoofProfilePhoneEnabled))
    if settings.spoofProfilePhoneEnabled {
        entries.append(.spoofPhoneInput(settings.spoofProfilePhoneValue))
    }
    entries.append(.spoofFooter)
    return entries
}

func ayuMiscController(context: AccountContext, focus: ShadowSettingsSearchItem? = nil) -> ViewController {
    let linkRows = ShadowSettingsLinkRows()
    var focusedIndex: Int?
    let arguments = AyuMiscArguments(
        updateSpoofIdEnabled: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfileIdEnabled = value; return s }
        },
        updateSpoofIdValue: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfileIdValue = value; return s }
        },
        updateSpoofDcEnabled: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfileDcEnabled = value; return s }
        },
        updateSpoofDcValue: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfileDcValue = value; return s }
        },
        updateSpoofPhoneEnabled: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfilePhoneEnabled = value; return s }
        },
        updateSpoofPhoneValue: { value in
            ayuUpdateSettings(context: context) { var s = $0; s.spoofProfilePhoneValue = value; return s }
        }
    )

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        ayuGramSettings(postbox: context.account.postbox)
    )
    |> deliverOnMainQueue
    |> map { presentationData, settings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Подмена профиля"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = ayuMiscEntries(settings: settings)
        linkRows.stableIds = entries.map { $0.stableId }
        focusedIndex = shadowSettingsFocusIndex(stableIds: entries.map { $0.stableId }, target: focus)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: shadowSettingsInitialScroll(index: focusedIndex), animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    shadowSettingsInstallLinkMenu(controller: controller, context: context, screen: "profile", rows: linkRows)
    if focus != nil {
        shadowSettingsInstallFocus(controller: controller, index: { focusedIndex }, color: shadowSettingsPulseColor(context.sharedContext.currentPresentationData.with { $0 }.theme))
    }
    return controller
}

// Shadow: 0xRRGGBB of a color; extended-range components (the system picker
// can return them) are clamped to 0...1.
private func shadowRGBValue(_ color: UIColor) -> Int32 {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return 0
    }
    func channel(_ value: CGFloat) -> Int32 {
        return Int32((min(1.0, max(0.0, value)) * 255.0).rounded())
    }
    return (channel(red) << 16) | (channel(green) << 8) | channel(blue)
}

// Shadow: "#RRGGBB" for a stored 0xRRGGBB value.
private func shadowHexColorString(_ value: Int32) -> String {
    let hex = String(UInt32(truncatingIfNeeded: value) & 0xFFFFFF, radix: 16, uppercase: true)
    return "#" + String(repeating: "0", count: max(0, 6 - hex.count)) + hex
}

// Shadow: the system color picker (UIColorPickerViewController, iOS 14+),
// presented natively; reports the final color when the picker is dismissed.
// iOS 13 gets a #RRGGBB text prompt instead.
private enum ShadowColorPicker {
    static func present(context: AccountContext, title: String, color: UIColor, completion: @escaping (UIColor) -> Void) {
        if #available(iOS 14.0, *) {
            ShadowSystemColorPicker.present(context: context, title: title, color: color, completion: completion)
            return
        }
        let alert = UIAlertController(title: title, message: "Цвет в формате #RRGGBB", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = shadowHexColorString(shadowRGBValue(color))
            field.autocapitalizationType = .allCharacters
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { [weak alert] _ in
            var text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.hasPrefix("#") {
                text.removeFirst()
            }
            if text.count == 6, let value = UInt32(text, radix: 16) {
                completion(UIColor(rgb: value))
            }
        }))
        context.sharedContext.mainWindow?.presentNative(alert)
    }
}

@available(iOS 14.0, *)
private final class ShadowSystemColorPicker: NSObject, UIColorPickerViewControllerDelegate {
    private static var active: ShadowSystemColorPicker?
    private let completion: (UIColor) -> Void

    private init(completion: @escaping (UIColor) -> Void) {
        self.completion = completion
        super.init()
    }

    static func present(context: AccountContext, title: String, color: UIColor, completion: @escaping (UIColor) -> Void) {
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.selectedColor = color
        picker.supportsAlpha = false
        let delegate = ShadowSystemColorPicker(completion: completion)
        ShadowSystemColorPicker.active = delegate
        picker.delegate = delegate
        context.sharedContext.mainWindow?.presentNative(picker)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.completion(viewController.selectedColor)
        ShadowSystemColorPicker.active = nil
    }
}

// Shadow: sends crash reports (JSON from MetricKit) as files to a chat, then deletes them.
private func shadowSendCrashReports(context: AccountContext, peerId: EnginePeer.Id, reports: [ShadowCrashReports.Report], completion: @escaping () -> Void) {
    var messages: [EnqueueMessage] = []
    let info = "Shadow \(ShadowVersion.full) (\(ShadowUpdateCheck.installedBuild.map { "\($0)" } ?? "?")), iOS \(UIDevice.current.systemVersion)"
    for (index, report) in reports.enumerated() {
        guard let data = try? Data(contentsOf: report.url) else {
            continue
        }
        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
        context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data)
        let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/json", size: Int64(data.count), attributes: [.FileName(fileName: report.url.lastPathComponent)], alternativeRepresentations: [])
        messages.append(.message(text: index == 0 ? info : "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
    }
    guard !messages.isEmpty else {
        return
    }
    let _ = (enqueueMessages(account: context.account, peerId: peerId, messages: messages)
    |> deliverOnMainQueue).startStandalone(next: { ids in
        if ids.contains(where: { $0 != nil }) {
            for report in reports {
                ShadowCrashReports.shared.remove(report)
            }
        }
        completion()
    })
}
