import Foundation

public enum ShadowSettingsTransferError: Error, LocalizedError {
    case invalidFormat
    case unsupportedVersion(Int)
    case invalidValue(String)
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidFormat: return "Это не файл настроек Shadow или файл повреждён."
        case let .unsupportedVersion(version): return "Версия формата \(version) не поддерживается. Обновите Shadow. Настройки не изменены."
        case let .invalidValue(key): return "Недопустимое значение настройки: \(key). Ничего не импортировано."
        case .tooLarge: return "Файл настроек превышает лимит 1 МБ."
        }
    }
}

public enum ShadowSettingValue: Equatable {
    case bool(Bool)
    case integer(Int64)
    case text(String)
}

// A deliberately closed allowlist. New account fields are NOT exported until
// explicitly reviewed here and in ShadowSettingsTransfer's key-path mapping.
public struct ShadowSettingsDocument: Codable, Equatable {
    public static let maximumBytes = 1024 * 1024
    public static let booleanKeys: Set<String> = [
        "keepDeletedMessages", "keepDeletedSecretChatMessages", "saveEditHistory", "showEditComparisonAction", "keepSelfDestructMedia",
        "ghostMode", "hideOnlineStatus", "hideTyping", "hideReadReceipts",
        "hideStoryViews", "askBeforeStoryView", "sendViaScheduled", "sendWithoutOnline",
        "showMessageSeconds", "editedIndicatorAsPencil", "regularEmojiFirst",
        "doubleTapToEdit", "showExactLastSeen", "showExactLastSeenSeconds",
        "wideChannelPosts", "showExactViewCounts", "showForwardCount", "preferUsernameForNonContacts", "preferUsernameForBots",
        "hideAllChatsFolder", "disableStoryCameraSwipe", "foldersAtBottom", "hideBottomSearch", "compactBottomBar",
        "allowSaveRestrictedContent", "roundVideoUseBackCamera", "customVideoMessageSpeed", "showCameraTile",
        "cameraTileLivePreview", "cameraTileCompact", "cameraTileNewCamera", "mediaUploadAccelerator", "confirmCalls", "saveDestructingMedia",
        "saveAllIncomingMedia", "mediaAutoCleanKeepPinned", "mediaAutoCleanKeepChannels",
        "mediaAutoCleanKeepBots", "showProfileId", "showProfileDC",
        "showRegistrationDate", "hideOwnPhoneNumber",
        "hideStoriesBar", "hideGiftButton", "hideGreetingSticker", "offerGhostBeforeStories", "hidePremiumBadges", "hideSponsoredMessages", "adFilterChannels", "adFilterGroups", "adFilterForwarded", "adHideCompletely", "showChatStreak", "chatStatsCountDeleted", "chatSnow", "messageFilterShowPlaceholder", "spyExcludeBots", "updateChannelBeta", "unlimitedPinnedChats", "localVoiceTranscription", "voiceTimeRoundVideos", "voiceTimeInPlayer", "replyTimecode", "chatVoiceSpeed", "monochromeSettingsIcons", "compactChatList", "chatBannersEnabled", "businessBotPinned", "businessBotPinnedFirst", "businessBotPinnedCompact", "silentSend", "unlimitedFavorites", "localChatTranslation", "paperclipMenu", "paperclipPrankImitation", "inputToolbar", "onlineHistory", "activityOnline", "onlineHistorySelectedOnly", "spyExcludeChannels", "spyExcludeGroups", "saveViewedStories",
        "screenshotAnonymize", "screenshotAnonymizeOwn", "screenshotAnonymizeOthers", "screenshotEnabled", "screenshotAvatars", "screenshotNames", "screenshotBadges", "screenshotTime",
        "spoofProfileIdEnabled", "spoofProfileDcEnabled", "spoofProfilePhoneEnabled", "customBannerEnabled", "customProfileBackgroundEnabled", "customProfileBackgroundForOthers", "customProfileBackgroundForSettings", "customProfileBackgroundFromAvatar"
    ]
    public static let textKeys: Set<String> = ["paperclipActions", "inputToolbarButtons", "inputTranslateTemplates", "editedIndicatorText", "deletedIndicatorText", "spoofProfileIdValue", "spoofProfileDcValue", "spoofProfilePhoneValue"]
    // Lists and tables, as JSON text (ShadowSettingsTransfer encodes and checks
    // them): message filters, shadow ban, quick reply templates, header
    // buttons, per-chat Ghost Mode rules (1.9.1: the file carries everything),
    // spy exclusions.
    public static let jsonKeys: Set<String> = ["messageFilters", "shadowBannedPeerIds", "quickReplyTemplates", "headerButtons", "chatPrivacyRules", "spyExcludedPeerIds", "onlineHistoryPeerIds"]
    public static let maximumJSONBytes = 256 * 1024
    public static let integerKeys: Set<String> = [
        "mediaAutoCleanInterval", "attachmentSizeLimit", "editHistoryRetention", "bottomBarScrollMode", "ghostAccountMode",
        "screenshotBackground", "screenshotCustomColorARGB",
        "settingsIconBackgroundColor", "settingsIconGlyphColor", "voiceTimeFormat", "replyTimecodeMode", "businessBotPinnedLayout", "paperclipPrankSeconds", "paperclipPrankSendSeconds", "silentSendMode", "silentSendFrom", "silentSendTo", "mediaSendQuality", "activityOnlineDuration", "chatSnowIntensity"
    ]
    private static let ageIntervals: Set<Int64> = [0, 86400, 259200, 604800, 1209600, 2592000, 7776000, 15552000, 31536000]
    private static let sizeLimits: Set<Int64> = [0, 314572800, 1073741824, 2147483648, 5368709120, 6442450944, 12884901888]

    public let version: Int
    public let exportedAt: String
    public let settings: [String: ShadowSettingValue]

    private enum CodingKeys: String, CodingKey { case format, version, exportedAt, settings }
    private struct SettingKey: CodingKey {
        let stringValue: String
        var intValue: Int? { return nil }
        init(_ value: String) { self.stringValue = value }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(settings: [String: ShadowSettingValue], date: Date = Date()) throws {
        try Self.validate(settings)
        self.version = 1
        self.exportedAt = ISO8601DateFormatter().string(from: date)
        self.settings = settings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(String.self, forKey: .format) == "shadow-settings" else {
            throw ShadowSettingsTransferError.invalidFormat
        }
        let version = try container.decode(Int.self, forKey: .version)
        guard version == 1 else { throw ShadowSettingsTransferError.unsupportedVersion(version) }
        self.version = version
        self.exportedAt = try container.decode(String.self, forKey: .exportedAt)
        guard ISO8601DateFormatter().date(from: self.exportedAt) != nil else {
            throw ShadowSettingsTransferError.invalidFormat
        }
        let values = try container.nestedContainer(keyedBy: SettingKey.self, forKey: .settings)
        var settings: [String: ShadowSettingValue] = [:]
        // Decode only known fields. Unknown nested values are ignored too.
        for key in values.allKeys {
            do {
                if Self.booleanKeys.contains(key.stringValue) {
                    settings[key.stringValue] = .bool(try values.decode(Bool.self, forKey: key))
                } else if Self.textKeys.contains(key.stringValue) || Self.jsonKeys.contains(key.stringValue) {
                    settings[key.stringValue] = .text(try values.decode(String.self, forKey: key))
                } else if Self.integerKeys.contains(key.stringValue) {
                    settings[key.stringValue] = .integer(try values.decode(Int64.self, forKey: key))
                }
            } catch {
                throw ShadowSettingsTransferError.invalidValue(key.stringValue)
            }
        }
        try Self.validate(settings)
        self.settings = settings
    }

    private static func validate(_ settings: [String: ShadowSettingValue]) throws {
        guard !settings.isEmpty else { throw ShadowSettingsTransferError.invalidFormat }
        for (key, value) in settings {
            switch value {
            case .bool where booleanKeys.contains(key): break
            case let .text(text) where key == "paperclipActions" && text.count <= 600: break
            case let .text(text) where (key == "inputToolbarButtons" || key == "inputTranslateTemplates") && text.count <= 200: break
            case let .text(text) where textKeys.contains(key) && text.count <= 64: break
            case let .text(text) where jsonKeys.contains(key) && text.utf8.count <= maximumJSONBytes: break
            case let .integer(number) where key == "mediaAutoCleanInterval" && ageIntervals.contains(number): break
            case let .integer(number) where key == "attachmentSizeLimit" && sizeLimits.contains(number): break
            // ShadowEditHistoryRetention choices: like deleted, never, 1 day … 1 year.
            case let .integer(number) where key == "editHistoryRetention" && (0...9).contains(number): break
            // ShadowActivityOnline choices: 30 s, 1, 2, 5 min.
            case let .integer(number) where key == "activityOnlineDuration" && (0...3).contains(number): break
            case let .integer(number) where key == "bottomBarScrollMode" && (0...3).contains(number): break
            // ShadowVoiceTime formats.
            case let .integer(number) where key == "voiceTimeFormat" && (0...5).contains(number): break
            // ShadowReplyTimecode modes: always, ask.
            case let .integer(number) where key == "replyTimecodeMode" && (0...1).contains(number): break
            // ShadowBusinessBotPanel.Layout: split, stacked, icon, pinned only.
            case let .integer(number) where key == "businessBotPinnedLayout" && (0...3).contains(number): break
            case let .integer(number) where key == "paperclipPrankSeconds" && (1...60).contains(number): break
            case let .integer(number) where key == "paperclipPrankSendSeconds" && (0...60).contains(number): break
            // ShadowSilentSend: modes always, schedule; minutes after midnight.
            case let .integer(number) where key == "silentSendMode" && (0...1).contains(number): break
            case let .integer(number) where (key == "silentSendFrom" || key == "silentSendTo") && (0...1439).contains(number): break
            // ShadowMediaSendQuality: stock, always HD, as files.
            case let .integer(number) where key == "mediaSendQuality" && (0...2).contains(number): break
            case let .integer(number) where key == "chatSnowIntensity" && ShadowSnowIntensity(rawValue: Int32(clamping: number)) != nil: break
            // ShadowGhostAccountMode raw values: manual, alwaysOn, alwaysOff, followPrevious.
            case let .integer(number) where key == "ghostAccountMode" && (0...3).contains(number): break
            // Keep raw 3 valid for backward-compatible imports: old format used 3 for black.
            case let .integer(number) where key == "screenshotBackground" && (0...3).contains(number): break
            case let .integer(number) where key == "screenshotCustomColorARGB" && number >= Int64(Int32.min) && number <= Int64(Int32.max): break
            // 0xRRGGBB.
            case let .integer(number) where (key == "settingsIconBackgroundColor" || key == "settingsIconGlyphColor") && (0...0xFFFFFF).contains(number): break
            default: throw ShadowSettingsTransferError.invalidValue(key)
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("shadow-settings", forKey: .format)
        try container.encode(self.version, forKey: .version)
        try container.encode(self.exportedAt, forKey: .exportedAt)
        var values = container.nestedContainer(keyedBy: SettingKey.self, forKey: .settings)
        for (key, value) in self.settings {
            switch value {
            case let .bool(value): try values.encode(value, forKey: SettingKey(key))
            case let .integer(value): try values.encode(value, forKey: SettingKey(key))
            case let .text(value): try values.encode(value, forKey: SettingKey(key))
            }
        }
    }

    public static func decode(_ data: Data) throws -> ShadowSettingsDocument {
        guard data.count <= Self.maximumBytes else { throw ShadowSettingsTransferError.tooLarge }
        do {
            return try JSONDecoder().decode(Self.self, from: data)
        } catch let error as ShadowSettingsTransferError {
            throw error
        } catch {
            throw ShadowSettingsTransferError.invalidFormat
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw ShadowSettingsTransferError.tooLarge }
        return data
    }
}

// Shadow: the settings file type (1.9.1). Declared in the app's Info.plist
// (UTExportedTypeDeclarations + CFBundleDocumentTypes, app.shadow.settings),
// so the share sheet, AirDrop and Files open it in Shadow.
public enum ShadowSettingsFile {
    public static let typeIdentifier = "app.shadow.settings"
    public static let fileExtension = "shadow-settings"
    public static let exportFileName = "Shadow.shadow-settings"

    // Opened by the system (share sheet, AirDrop, Files): only the own type.
    public static func isSettingsFile(_ url: URL) -> Bool {
        return url.isFileURL && url.pathExtension.lowercased() == fileExtension
    }

    // A file sent in a chat: the own type and older exports (*.shadow-settings.json).
    public static func isSettingsFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasSuffix("." + fileExtension) || lower.hasSuffix("." + fileExtension + ".json")
    }

    // Only the system copy in this app's Documents/Inbox belongs to us.
    // A chat's media cache and user-selected files must survive import failures.
    public static func discardInboxCopy(_ url: URL, fileManager: FileManager = .default) {
        guard isSettingsFile(url),
              let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first,
              url.deletingLastPathComponent().resolvingSymlinksInPath().path == documents.appendingPathComponent("Inbox").resolvingSymlinksInPath().path,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return
        }
        try? fileManager.removeItem(at: url)
    }

    private static let stagingPrefix = "shadow-settings-in-"

    public static func takeIncoming(_ url: URL, fileManager: FileManager = .default) -> URL? {
        guard url.isFileURL else { return nil }
        let directory = fileManager.temporaryDirectory.appendingPathComponent(stagingPrefix + UUID().uuidString, isDirectory: true)
        let target = directory.appendingPathComponent(exportFileName)
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            // Never recursively copy a directory named like a settings file.
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize, size <= ShadowSettingsDocument.maximumBytes else {
                return nil
            }
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            try fileManager.copyItem(at: url, to: target)
        } catch {
            try? fileManager.removeItem(at: directory)
            return nil
        }
        discardInboxCopy(url, fileManager: fileManager)
        return target
    }

    // Only remove a folder created by takeIncoming, never the caller's original.
    public static func discard(_ file: URL, fileManager: FileManager = .default) {
        let directory = file.deletingLastPathComponent()
        let name = directory.lastPathComponent
        guard file.isFileURL, file.lastPathComponent == exportFileName,
              name.hasPrefix(stagingPrefix), UUID(uuidString: String(name.dropFirst(stagingPrefix.count))) != nil,
              directory.deletingLastPathComponent().resolvingSymlinksInPath().path == fileManager.temporaryDirectory.resolvingSymlinksInPath().path else {
            return
        }
        try? fileManager.removeItem(at: directory)
    }
}
