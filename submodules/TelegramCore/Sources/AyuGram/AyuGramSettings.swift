import Foundation
import Postbox
import SwiftSignalKit

// AyuGram fork settings. Kept in a single, self-contained file so it can be
// re-applied on top of upstream with minimal merge friction. The preferences
// key uses a deliberately high raw value (well above upstream's range) to avoid
// colliding with keys that upstream may add over time.
public extension PreferencesKeys {
    static let ayuGramSettings: ValueBoxKey = {
        let key = ValueBoxKey(length: 4)
        key.setInt32(0, value: 1000)
        return key
    }()
}

public enum ShadowChatPrivacyValue: Int32, Codable, Equatable {
    case inherit = 0
    case allow = 1
    case hide = 2
}

public enum ShadowGhostAccountMode: Int32, Codable, Equatable {
    case manual = 0
    case alwaysOn = 1
    case alwaysOff = 2
    case followPrevious = 3
}

public struct ShadowChatPrivacyRule: Codable, Equatable {
    public var readReceipts: ShadowChatPrivacyValue
    public var inputActivity: ShadowChatPrivacyValue

    public init(readReceipts: ShadowChatPrivacyValue = .inherit, inputActivity: ShadowChatPrivacyValue = .inherit) {
        self.readReceipts = readReceipts
        self.inputActivity = inputActivity
    }

    public var isDefault: Bool {
        return self.readReceipts == .inherit && self.inputActivity == .inherit
    }
}

// Postbox cannot encode a Dictionary<String, Codable struct> directly: its
// unkeyed container would mix string keys with object values and traps. Store
// per-chat overrides as a homogeneous array of keyed records instead.
private struct ShadowChatPrivacyRuleRecord: Codable, Equatable {
    let peerId: String
    let readReceipts: Int32
    let inputActivity: Int32

    init(peerId: String, rule: ShadowChatPrivacyRule) {
        self.peerId = peerId
        self.readReceipts = rule.readReceipts.rawValue
        self.inputActivity = rule.inputActivity.rawValue
    }

    var rule: ShadowChatPrivacyRule {
        return ShadowChatPrivacyRule(
            readReceipts: ShadowChatPrivacyValue(rawValue: self.readReceipts) ?? .inherit,
            inputActivity: ShadowChatPrivacyValue(rawValue: self.inputActivity) ?? .inherit
        )
    }

    private enum CodingKeys: String, CodingKey {
        case peerId
        case readReceipts
        case inputActivity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.peerId = try container.decode(String.self, forKey: .peerId)
        self.readReceipts = try container.decodeIfPresent(Int32.self, forKey: .readReceipts) ?? ShadowChatPrivacyValue.inherit.rawValue
        self.inputActivity = try container.decodeIfPresent(Int32.self, forKey: .inputActivity) ?? ShadowChatPrivacyValue.inherit.rawValue
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.peerId, forKey: .peerId)
        try container.encode(self.readReceipts, forKey: .readReceipts)
        try container.encode(self.inputActivity, forKey: .inputActivity)
    }
}

public struct AyuGramSettings: Codable, Equatable {
    public var messageScreenshot = ShadowMessageScreenshotSettings()
    public var preferUsernameForNonContacts: Bool = false
    public var preferUsernameForBots: Bool = false
    // Account-scoped overrides keyed by the stable peer id string.
    public var chatPrivacyRules: [String: ShadowChatPrivacyRule] = [:]
    // Shadow: AyuGram Desktop style regex filters (ShadowMessageFilters.swift).
    public var messageFilters: [ShadowMessageFilter] = []
    // true: a matched message turns into a "Скрыто локальным фильтром" stub;
    // false: it disappears from the chat entirely.
    public var messageFilterShowPlaceholder: Bool = true
    // Shadow: shadow ban — messages of these users are hidden like filtered
    // ones (stub or entirely, per messageFilterShowPlaceholder), without
    // blocking them.
    public var shadowBannedPeerIds: [Int64] = []
    // Shadow: spy exclusions. The spy (edit history, kept deletions, auto-saved
    // incoming media) skips these chats (PeerId.toInt64(), like
    // shadowBannedPeerIds) and, with spyExcludeBots, bot-authored messages.
    public var spyExcludeBots: Bool = true
    public var spyExcludedPeerIds: [Int64] = []
    public var spyExcludeChannels: Bool = false
    public var spyExcludeGroups: Bool = false
    // Shadow: opt in to the beta release channel (shadow-update.json "beta").
    public var updateChannelBeta: Bool = false
    // Clean interface (all off by default).
    public var hideStoriesBar: Bool = false
    public var hideGiftButton: Bool = false
    // Shadow: an empty private chat shows plain "no messages" instead of the
    // greeting sticker card (one tap there sends the sticker).
    public var hideGreetingSticker: Bool = false
    // Shadow: before someone else's story, while Ghost Mode is off, offer to
    // turn it on (the view would otherwise be visible to the author).
    public var offerGhostBeforeStories: Bool = false
    public var hidePremiumBadges: Bool = false
    public var hideSponsoredMessages: Bool = false
    // Shadow: ads by their legal marking (ShadowAdFilter.swift), per place:
    // channel posts, group messages, forwarded messages in groups and private
    // chats.
    public var adFilterChannels: Bool = true
    public var adFilterGroups: Bool = false
    public var adFilterForwarded: Bool = false
    // true: a hidden ad leaves no trace; false: a "Скрыта реклама" stub.
    // Separate from messageFilterShowPlaceholder (Folzy, 2026-10-08).
    public var adHideCompletely: Bool = true
    // Shadow: «Общаемся N дней подряд» in private chat profiles (ShadowChatStreak.swift).
    public var showChatStreak: Bool = true
    // Shadow: «Лента» (beta) — a tab with channel posts (ShadowFeed.swift).
    public var feedEnabled: Bool = false
    public var feedAutoplay: Bool = true
    public var feedShowFolders: Bool = false
    public var feedIncludeMuted: Bool = true
    public var feedIncludeArchived: Bool = false
    public var feedMarkRead: Bool = true
    // ShadowFeed.Position: 0 left of contacts, 1 between chats and profile, 2 right of profile.
    public var feedPosition: Int32 = 1
    // Shadow: «Итоги чатов» count messages kept after deletion (1.9.3).
    public var chatStatsCountDeleted: Bool = true
    // Pin more chats than the server limit. Extra pins live on this device only.
    public var unlimitedPinnedChats: Bool = true
    // On-device transcription of voice messages for accounts without Premium.
    public var localVoiceTranscription: Bool = true
    // Shadow: the time under voice messages (ShadowVoiceTime formats 0...5),
    // also on round videos and in the top player when those toggles are on.
    public var voiceTimeFormat: Int32 = 0
    public var voiceTimeRoundVideos: Bool = true
    public var voiceTimeInPlayer: Bool = false
    // Shadow: a timecode in text replies to voice messages and round videos
    // (ShadowReplyTimecode modes: 0 always, 1 ask).
    public var replyTimecode: Bool = false
    public var replyTimecodeMode: Int32 = 1
    // Shadow: the player bar speed button sets the speed of the chat the voice
    // message plays from (ShadowChatVoiceSpeed).
    public var chatVoiceSpeed: Bool = false
    // Shadow: buttons of the root chat list header (ShadowHeaderButtons.swift).
    public var headerButtons: ShadowHeaderButtons = .stock
    // Local quick reply templates inserted into the composer.
    public var quickReplyTemplates: [String] = []
    public static let quickReplyTemplatesLimit = 50
    public static let quickReplyTemplateMaxLength = 4096
    // Monochrome settings icons (like the iOS tinted home screen): every
    // settings icon gets one background color and one glyph color (0xRRGGBB).
    public var monochromeSettingsIcons: Bool = false
    // Compact chat list rows: smaller avatar, one line of preview.
    public var compactChatList: Bool = false
    // «Фоны чатов»: a photo behind chosen chats' rows (ShadowChatBanners.swift).
    public var chatBannersEnabled: Bool = false
    // Shadow: the pinned message stays in the chat header when a business bot
    // manages the chat (ShadowBusinessBotPanel: layout, pinned first, bot
    // without the name in «Пополам»).
    public var businessBotPinned: Bool = true
    public var businessBotPinnedLayout: Int32 = 0
    public var businessBotPinnedFirst: Bool = false
    public var businessBotPinnedCompact: Bool = false
    // Shadow: «Тихая отправка» — messages go without a sound by default,
    // always or between silentSendFrom and silentSendTo (minutes after local
    // midnight, ShadowSilentSend).
    public var silentSend: Bool = false
    public var silentSendMode: Int32 = 0
    public var silentSendFrom: Int32 = 0
    public var silentSendTo: Int32 = 420
    // Shadow: «Качество фото» of the media picker (ShadowMediaSendQuality).
    public var mediaSendQuality: Int32 = 0
    // Shadow: «Ускорение отправки медиа» — bigger upload parts, more parts at once and several files of
    // an album at a time (ShadowUploadTuning). Off: Telegram's own numbers.
    public var mediaUploadAccelerator: Bool = false
    // Shadow: «Безлимитное избранное» — favourite stickers and saved GIFs over
    // Telegram's limit stay on this device (ShadowUnlimitedFavorites).
    public var unlimitedFavorites: Bool = true
    // Shadow: chats are translated on the device (Apple Translation, iOS 18+)
    // without Premium and without Telegram's server (shadowLocalChatTranslation
    // in TranslateUI).
    public var localChatTranslation: Bool = true
    // Shadow: «Меню скрепки» — holding the attachment button in a chat opens a
    // menu of quick actions (ShadowPaperclip): activity imitation
    // (ShadowActivityImitation) and pranks from the admin catalog. Off: the
    // button works as in Telegram.
    public var paperclipMenu: Bool = false
    // The actions in that menu, in order (ShadowPaperclip.parseActions).
    public var paperclipActions: String = ShadowPaperclip.defaultActions
    // A prank voice or round video is preceded by «записывает…» for
    // paperclipPrankSeconds; off: it is just forwarded without the author.
    public var paperclipPrankImitation: Bool = true
    public var paperclipPrankSeconds: Int32 = ShadowPaperclip.defaultPrankSeconds
    // Then «отправляет…» (voice, round video) for this long before it is sent;
    // 0 skips that phase.
    public var paperclipPrankSendSeconds: Int32 = ShadowPaperclip.defaultPrankSendSeconds
    // Shadow 2.0.0: «Панель форматирования» under the input field
    // (ShadowInputToolbar), with these buttons in this order.
    public var inputToolbar: Bool = true
    public var inputToolbarButtons: String = ShadowInputToolbar.defaultButtons
    // «Перевод при отправке»: the language pairs offered when it is turned on
    // (ShadowInputTranslation); the active pair is device state.
    public var inputTranslateTemplates: String = ShadowInputTranslation.defaultTemplates
    // Local history of when contacts were online (ShadowOnlineHistory).
    public var onlineHistory: Bool = false
    // With onlineHistorySelectedOnly, only the chats in onlineHistoryPeerIds
    // (PeerId.toInt64()) are recorded and shown.
    public var onlineHistorySelectedOnly: Bool = false
    public var onlineHistoryPeerIds: [Int64] = []
    // «В сети по активности» (ShadowActivityOnline): someone who hides their
    // last seen shows as online for 5 minutes after a message, a read or
    // typing, instead of Telegram's 30 seconds.
    public var activityOnline: Bool = false
    // How long, as a ShadowActivityOnline choice number (1 minute by default).
    public var activityOnlineDuration: Int32 = ShadowActivityOnline.defaultChoice
    // Keep a local copy of viewed stories (ShadowStoryArchive).
    public var saveViewedStories: Bool = false
    public var settingsIconBackgroundColor: Int32 = 0x1C1C1E
    public var settingsIconGlyphColor: Int32 = 0xFFFFFF
    // Anti-deletion
    public var keepDeletedMessages: Bool
    // Secret chats use a separate local deletion pipeline. Keep this opt-in so
    // enabling anti-delete for cloud chats does not silently change secret-chat
    // behaviour. The saved content never leaves this account's local Postbox.
    public var keepDeletedSecretChatMessages: Bool
    public var saveEditHistory: Bool
    // Keep the comparison action out of every message menu until requested.
    public var showEditComparisonAction: Bool = false
    // Keep opened self-destruct / view-once media in the chat instead of letting
    // it expire (and don't tell the sender it was opened).
    public var keepSelfDestructMedia: Bool
    // GHOST MODE (master presence gate)
    // Single master toggle. When off, no Ghost feature can take effect no
    // matter what its own granular toggle is set to — every effective gate
    // below is `ghostMode && <granular flag>`. The recording / uploading /
    // consumed gates have no granular toggle and follow Ghost Mode directly.
    public var ghostMode: Bool
    // How this account selects its master switch when it becomes active.
    public var ghostAccountMode: ShadowGhostAccountMode = .manual
    // Presence hiding
    public var hideOnlineStatus: Bool
    // Timestamp of the last server-confirmed online -> offline transition.
    // Telegram deliberately stores our own peer as permanently online in the
    // local Postbox, so the own-profile header cannot derive this value from a
    // PeerPresence. Keep it account-scoped with the rest of the settings state.
    // Zero means that this build has not observed a confirmed transition yet.
    public var ghostLastSeenTimestamp: Int32
    public var hideTyping: Bool
    // Don't send read receipts to the server, so reading a chat never marks you
    // online and the sender never sees the "read" ticks.
    public var hideReadReceipts: Bool
    // Don't report viewed stories to their author.
    public var hideStoryViews: Bool
    // Before opening someone else's story while hideStoryViews is off, ask
    // whether to turn hideStoryViews on first. Never asked for own stories, and
    // never asked at all when hideStoryViews is already on.
    public var askBeforeStoryView: Bool
    // DELAYED SEND (Ghost)
    // Route outgoing messages through Telegram's native Scheduled Messages
    // (schedule_date) with a short delay instead of sending them immediately.
    // Scheduled sends are delivered by the server later and do NOT bump the
    // account's last-seen / online status — so the user never flashes online at
    // the moment of sending. Only effective while the full Ghost Mode is on.
    public var sendViaScheduled: Bool
    // Also re-assert "offline" right after a send completes, as an extra layer
    // for the (non-scheduled) fallback path. Only effective under Ghost Mode.
    public var sendWithoutOnline: Bool

    // MESSAGES
    // Render message timestamps as HH:MM:SS instead of HH:MM.
    public var showMessageSeconds: Bool
    // Replace the "Изменено" ("edited") text label next to the timestamp with a
    // small pencil icon, Swiftgram/exteraGram-style, instead of the localized word.
    public var editedIndicatorAsPencil: Bool
    // When editedIndicatorAsPencil is on, overrides the default "✎" with this
    // string instead (custom text or a single emoji). Empty = use the default.
    public var editedIndicatorText: String
    // Overrides the default "🗑" anti-delete badge (StringForMessageTimestampStatus)
    // with this string instead (custom text or a single emoji). Empty = default.
    // Unlike editedIndicatorAsPencil this has no separate on/off switch: the
    // anti-delete badge itself is always shown for a kept-deleted message, this
    // setting only changes what glyph it uses.
    public var deletedIndicatorText: String
    // In the emoji keyboard, list the plain Unicode emoji group right after
    // "recent" instead of after every custom/premium emoji pack (Swiftgram-style).
    public var regularEmojiFirst: Bool
    // Double-tapping one of your own messages opens the edit interface.
    public var doubleTapToEdit: Bool
    // Show the exact clock time of a peer's last-seen in the chat header
    // subtitle (e.g. "last seen at 12:10") instead of Telegram's fuzzy relative
    // phrase ("last seen 1 hour ago"), whenever the client actually has a
    // precise timestamp to show.
    public var showExactLastSeen: Bool
    // When showExactLastSeen is on, additionally append seconds to the exact
    // last-seen time (e.g. "last seen at 12:10:12" instead of "12:10"). Has no
    // effect unless showExactLastSeen is enabled.
    public var showExactLastSeenSeconds: Bool

    // Render channel (broadcast) posts at full bubble width so long articles and
    // news posts use more horizontal space. Only affects broadcast channels;
    // private chats and groups are untouched.
    public var wideChannelPosts: Bool

    // Show the exact view count on channel posts (e.g. "5678") instead of
    // Telegram's default abbreviated form ("5.6K"). Only affects post views;
    // reply/reaction/forward counts elsewhere are untouched.
    public var showExactViewCounts: Bool

    // Show how many times a message was forwarded, next to the timestamp (after
    // the view count). Server only provides this for channel posts, like views.
    public var showForwardCount: Bool

    // CHATS
    // Completely hide the "All Chats" folder tab from the chat list.
    public var hideAllChatsFolder: Bool
    // Disable the horizontal chat-list gesture that opens the story camera.
    // Story creation buttons and every other camera entry point stay enabled.
    public var disableStoryCameraSwipe: Bool
    // Move the chat-folder tab strip from below the search bar to a floating
    // panel above the bottom tab bar (Swiftgram-style). Independent of the
    // other two bottom-bar toggles below.
    public var foldersAtBottom: Bool
    // Hide the floating search button that normally sits in the bottom tab
    // bar next to Contacts/Chats/Settings. The main search field at the top
    // of the chat list is never affected.
    public var hideOtherAccountsSettingsBadge: Bool = false
    public var hideBottomSearch: Bool
    // Render the bottom tab bar (Contacts/Chats/Settings) without text labels
    // and at a reduced height, similar to a compact iOS tab bar.
    public var compactBottomBar: Bool
    // 0: always visible, 1: hide on downward scroll, 2: also show on stop.
    public var bottomBarScrollMode: Int32
    // Neutralise copy-protection: allow copy / forward / save in protected
    // (copy-restricted) chats and private channels, exactly like AyuGram.
    public var allowSaveRestrictedContent: Bool

    // Start round-video ("кружки") recording with the rear camera by default
    // instead of the front camera.
    public var roundVideoUseBackCamera: Bool
    // Enable changing a recorded round video's speed before sending. The speed
    // is baked into the outgoing video and audio, so recipients see the same
    // result in every Telegram client.
    public var customVideoMessageSpeed: Bool

    // Show the live-camera tile as the first cell of the default chat
    // attachment/gallery picker grid.
    public var showCameraTile: Bool
    // Start the camera tile's live viewfinder preview immediately instead of a
    // static icon until tapped. Only meaningful while showCameraTile is on.
    public var cameraTileLivePreview: Bool
    // Shadow: the camera tile takes one grid cell instead of a cell-wide,
    // two-row column (more media visible at once).
    public var cameraTileCompact: Bool
    // Shadow (2.3.1): the gallery camera tile hands its running camera to Telegram 13.2's new chat
    // camera. Off (default): the 2.2.x tile and camera (TGAttachmentCameraView), which the
    // tile settings above were made for; 13.2's handoff froze the camera.
    public var cameraTileNewCamera: Bool

    // Ask for confirmation before placing an outgoing audio/video call.
    // Protects against accidental taps; never affects incoming calls.
    public var confirmCalls: Bool

    // MEDIA PERSISTENCE (fork-local gallery)
    // Back up view-once / self-destruct media to the private AyuGram gallery
    // before it self-destructs, so it survives locally even after the sender's
    // copy expires. Independent of Ghost Master.
    public var saveDestructingMedia: Bool
    // Auto-save every incoming media (photos, videos, documents, voice, round
    // videos) into the private AyuGram gallery, independent of the system
    // "Save to Camera Roll" and of copy-protection.
    public var saveAllIncomingMedia: Bool
    // Periodic auto-clean of the private gallery by age. Value is the maximum age
    // in seconds; 0 disables the age limit. Allowed steps (days): 86400 (1),
    // 259200 (3), 604800 (7), 1209600 (14), 2592000 (30), 7776000 (90),
    // 15552000 (180), 31536000 (365).
    public var mediaAutoCleanInterval: Int32
    // Maximum total size of the private gallery in bytes; 0 means unlimited. When
    // the gallery exceeds this size the oldest files are removed until it fits.
    // Works together with the age limit — both can be active at once.
    public var attachmentSizeLimit: Int64
    // When auto-cleaning, never remove media that belongs to a pinned chat.
    public var mediaAutoCleanKeepPinned: Bool
    // When auto-cleaning, never remove media that belongs to a channel.
    public var mediaAutoCleanKeepChannels: Bool
    // When auto-cleaning, never remove media that belongs to a bot.
    public var mediaAutoCleanKeepBots: Bool
    // How long the stored edit versions of a message live (ShadowEditHistoryRetention):
    // 0 follows mediaAutoCleanInterval, 1 never prunes them, 2... are fixed periods.
    public var editHistoryRetention: Int32

    // PROFILES
    // Show the peer's numeric ID (Bot API form) on the profile screen.
    public var showProfileId: Bool
    // Show the data-center (DC) the peer's profile photo is served from.
    public var showProfileDC: Bool
    // Show an estimated account registration date on the profile screen.
    public var showRegistrationDate: Bool
    // Completely hide the own phone-number row from the Settings/profile screen.
    // Unlike the visual phone spoof, this removes the plate entirely.
    public var hideOwnPhoneNumber: Bool

    // MISC — visual-only profile spoofing, intended for screenshots. These NEVER
    // touch real account data: not UserConfig, AccountState, PeerId, the real
    // phone number, nor anything sent to the server / used in API calls. They
    // only override what the profile UI renders locally.
    public var spoofProfileIdEnabled: Bool
    public var spoofProfileIdValue: String
    public var spoofProfileDcEnabled: Bool
    public var spoofProfileDcValue: String
    public var spoofProfilePhoneEnabled: Bool
    public var spoofProfilePhoneValue: String

    // CUSTOM BANNER — when on, a user-picked image (stored via AyuSavedMedia
    // under a fixed name) is drawn behind the chat-list top region. Off by
    // default; when off, or when no image is stored, the chat list looks stock.
    public var customBannerEnabled: Bool

    // CUSTOM PROFILE BACKGROUND — visual-only, like the misc profile spoofs
    // above: a user-picked image (stored via AyuSavedMedia) drawn behind the
    // avatar/name on the LOCAL "Мой профиль" screen only. Never sent to the
    // server, never seen by other users or on other Shadow instances. When on,
    // it replaces Telegram's own profile-color/status cover for that screen.
    public var customProfileBackgroundEnabled: Bool

    // Применять кастомный фон профиля для ВСЕХ профилей (друзей, контактов),
    // а не только для "Мой профиль". Работает только когда customProfileBackgroundEnabled = true.
    public var customProfileBackgroundForOthers: Bool

    // Применять кастомный фон профиля в экране Settings (где переключение аккаунтов, сверху мини-профиль).
    // Работает только когда customProfileBackgroundEnabled = true.
    public var customProfileBackgroundForSettings: Bool
    // Shadow 2.2.0: фон профиля — аватарка того, чей профиль открыт (если у него есть фото);
    // без фото остаётся выбранное изображение. Работает только когда customProfileBackgroundEnabled = true.
    public var customProfileBackgroundFromAvatar: Bool

    public static var defaultSettings: AyuGramSettings {
        return AyuGramSettings(
            keepDeletedMessages: true,
            keepDeletedSecretChatMessages: false,
            saveEditHistory: true,
            keepSelfDestructMedia: true,
            ghostMode: false,
            hideOnlineStatus: true,
            hideTyping: false,
            hideReadReceipts: true,
            hideStoryViews: true,
            askBeforeStoryView: false,
            sendViaScheduled: false,
            sendWithoutOnline: false,
            showMessageSeconds: false,
            editedIndicatorAsPencil: true,
            editedIndicatorText: "",
            deletedIndicatorText: "",
            regularEmojiFirst: false,
            doubleTapToEdit: false,
            showExactLastSeen: false,
            showExactLastSeenSeconds: false,
            wideChannelPosts: false,
            showExactViewCounts: false,
            showForwardCount: false,
            hideAllChatsFolder: false,
            disableStoryCameraSwipe: false,
            foldersAtBottom: false,
            hideBottomSearch: false,
            compactBottomBar: false,
            allowSaveRestrictedContent: true,
            roundVideoUseBackCamera: false,
            customVideoMessageSpeed: false,
            showCameraTile: true,
            cameraTileLivePreview: true,
            cameraTileCompact: false,
            cameraTileNewCamera: false,
            confirmCalls: false,
            saveDestructingMedia: true,
            saveAllIncomingMedia: false,
            mediaAutoCleanInterval: 0,
            attachmentSizeLimit: 0,
            mediaAutoCleanKeepPinned: true,
            mediaAutoCleanKeepChannels: false,
            mediaAutoCleanKeepBots: false,
            editHistoryRetention: ShadowEditHistoryRetention.followDeleted,
            showProfileId: true,
            showProfileDC: true,
            showRegistrationDate: true,
            hideOwnPhoneNumber: false,
            spoofProfileIdEnabled: false,
            spoofProfileIdValue: "",
            spoofProfileDcEnabled: false,
            spoofProfileDcValue: "",
            spoofProfilePhoneEnabled: false,
            spoofProfilePhoneValue: "",
            customBannerEnabled: false,
            customProfileBackgroundEnabled: false,
            customProfileBackgroundForOthers: false,
            customProfileBackgroundForSettings: false,
            customProfileBackgroundFromAvatar: false
        )
    }

    // Shadow: what every reader sees while the disguise is in Full mode
    // (ShadowDisguise): each fork feature off, stock Telegram behaviour. Never
    // stored — the real settings stay in Postbox untouched.
    public static var vanillaSettings: AyuGramSettings {
        var settings = AyuGramSettings.defaultSettings
        settings.messageScreenshot.enabled = false
        settings.unlimitedPinnedChats = false
        settings.localVoiceTranscription = false
        settings.keepDeletedMessages = false
        settings.keepDeletedSecretChatMessages = false
        settings.saveEditHistory = false
        settings.showEditComparisonAction = false
        settings.keepSelfDestructMedia = false
        settings.ghostMode = false
        settings.hideOnlineStatus = false
        settings.hideReadReceipts = false
        settings.hideStoryViews = false
        settings.editedIndicatorAsPencil = false
        settings.allowSaveRestrictedContent = false
        settings.saveDestructingMedia = false
        settings.showProfileId = false
        settings.showProfileDC = false
        settings.showRegistrationDate = false
        settings.adFilterChannels = false
        settings.adFilterGroups = false
        settings.adFilterForwarded = false
        settings.showChatStreak = false
        settings.feedEnabled = false
        settings.chatBannersEnabled = false
        settings.businessBotPinned = false
        settings.silentSend = false
        settings.mediaSendQuality = ShadowMediaSendQuality.stock
        settings.mediaUploadAccelerator = false
        settings.unlimitedFavorites = false
        settings.localChatTranslation = false
        settings.paperclipMenu = false
        settings.inputToolbar = false
        settings.activityOnline = false
        return settings
    }

    // Reading a chat sends a read receipt, which the server also treats as
    // activity and flips you "online". So whenever online is hidden we must also
    // suppress read receipts — otherwise opening a message would reveal you.
    // Ghost Mode is the master switch: with it off, no granular toggle below
    // can suppress anything on its own.
    public var suppressReadReceipts: Bool {
        return self.ghostMode && (self.hideReadReceipts || self.hideOnlineStatus)
    }

    public func chatPrivacyRule(peerId: PeerId) -> ShadowChatPrivacyRule {
        return self.chatPrivacyRules[String(peerId.toInt64())] ?? ShadowChatPrivacyRule()
    }

    public func suppressReadReceipts(peerId: PeerId) -> Bool {
        switch self.chatPrivacyRule(peerId: peerId).readReceipts {
        case .inherit: return self.suppressReadReceipts
        case .allow: return false
        case .hide: return true
        }
    }

    public func suppressInputActivity(peerId: PeerId, globalValue: Bool) -> Bool {
        switch self.chatPrivacyRule(peerId: peerId).inputActivity {
        case .inherit: return globalValue
        case .allow: return false
        case .hide: return true
        }
    }

    public func isShadowBanned(peerId: Int64) -> Bool {
        return self.shadowBannedPeerIds.contains(peerId)
    }

    public func isSpyExcluded(peerId: PeerId) -> Bool {
        return self.spyExcludedPeerIds.contains(peerId.toInt64())
    }

    public func isSpyExcluded(message: Message) -> Bool {
        if self.isSpyExcluded(peerId: message.id.peerId) {
            return true
        }
        if self.spyExcludeBots, let author = message.author as? TelegramUser, author.botInfo != nil {
            return true
        }
        if self.spyExcludeChannels || self.spyExcludeGroups {
            if let channel = message.peers[message.id.peerId] as? TelegramChannel {
                switch channel.info {
                case .broadcast:
                    if self.spyExcludeChannels {
                        return true
                    }
                case .group:
                    if self.spyExcludeGroups {
                        return true
                    }
                }
            } else if self.spyExcludeGroups, message.peers[message.id.peerId] is TelegramGroup {
                return true
            }
        }
        return false
    }

    public func recordsOnlineHistory(peerId: PeerId) -> Bool {
        if !self.onlineHistory {
            return false
        }
        return !self.onlineHistorySelectedOnly || self.onlineHistoryPeerIds.contains(peerId.toInt64())
    }

    public var adScope: ShadowAdScope {
        return ShadowAdScope(channels: self.adFilterChannels, groups: self.adFilterGroups, forwarded: self.adFilterForwarded)
    }

    public func matchesMessageFilter(text: String) -> Bool {
        guard !self.messageFilters.isEmpty else { return false }
        return shadowMessageFilterMatcher(for: self.messageFilters).hides(text: text)
    }

    // MARK: - Effective presence gates
    //
    // Ghost Mode is the master switch; each effective gate is
    // `ghostMode && <granular flag>`. Low-level interception points read these
    // effective properties, never the raw flags, so the master toggle can gate
    // everything at once — turning Ghost Mode off disables every Ghost feature
    // regardless of the state of its own granular toggle.
    public var effectiveHideOnline: Bool {
        return self.ghostMode && self.hideOnlineStatus
    }
    public var effectiveHideTyping: Bool {
        return self.ghostMode && self.hideTyping
    }
    public var effectiveHideRecording: Bool {
        return self.ghostMode
    }
    public var effectiveHideUploading: Bool {
        return self.ghostMode
    }
    public var effectiveHideConsumed: Bool {
        return self.ghostMode
    }
    // Story-view hiding and its confirmation prompt are also gated by Ghost
    // Mode: with the master switch off, viewing a story must behave exactly
    // like stock Telegram (report the view, never prompt), regardless of what
    // the granular toggles are set to.
    public var effectiveHideStoryViews: Bool {
        return self.ghostMode && self.hideStoryViews
    }
    public var effectiveAskBeforeStoryView: Bool {
        return self.ghostMode && self.askBeforeStoryView
    }
    // Delayed send only arms under the full Ghost Mode (per spec: "работает
    // только при включённом полном режиме призрака"). The stored `sendViaScheduled`
    // flag lets the user opt out even while Ghost Mode is on.
    public var effectiveSendViaScheduled: Bool {
        return self.ghostMode && self.sendViaScheduled
    }
    public var effectiveSendWithoutOnline: Bool {
        return self.ghostMode && self.sendWithoutOnline
    }

    public init(
        keepDeletedMessages: Bool,
        keepDeletedSecretChatMessages: Bool,
        saveEditHistory: Bool,
        showEditComparisonAction: Bool = false,
        keepSelfDestructMedia: Bool,
        ghostMode: Bool,
        hideOnlineStatus: Bool,
        hideTyping: Bool,
        hideReadReceipts: Bool,
        hideStoryViews: Bool,
        askBeforeStoryView: Bool,
        sendViaScheduled: Bool,
        sendWithoutOnline: Bool,
        showMessageSeconds: Bool,
        editedIndicatorAsPencil: Bool,
        editedIndicatorText: String,
        deletedIndicatorText: String,
        regularEmojiFirst: Bool,
        doubleTapToEdit: Bool,
        showExactLastSeen: Bool,
        showExactLastSeenSeconds: Bool,
        wideChannelPosts: Bool,
        showExactViewCounts: Bool,
        showForwardCount: Bool,
        hideAllChatsFolder: Bool,
        disableStoryCameraSwipe: Bool,
        foldersAtBottom: Bool,
        hideBottomSearch: Bool,
        compactBottomBar: Bool,
        allowSaveRestrictedContent: Bool,
        roundVideoUseBackCamera: Bool,
        customVideoMessageSpeed: Bool,
        showCameraTile: Bool,
        cameraTileLivePreview: Bool,
        cameraTileCompact: Bool,
        cameraTileNewCamera: Bool,
        confirmCalls: Bool,
        saveDestructingMedia: Bool,
        saveAllIncomingMedia: Bool,
        mediaAutoCleanInterval: Int32,
        attachmentSizeLimit: Int64,
        mediaAutoCleanKeepPinned: Bool,
        mediaAutoCleanKeepChannels: Bool,
        mediaAutoCleanKeepBots: Bool,
        editHistoryRetention: Int32,
        showProfileId: Bool,
        showProfileDC: Bool,
        showRegistrationDate: Bool,
        hideOwnPhoneNumber: Bool,
        spoofProfileIdEnabled: Bool,
        spoofProfileIdValue: String,
        spoofProfileDcEnabled: Bool,
        spoofProfileDcValue: String,
        spoofProfilePhoneEnabled: Bool,
        spoofProfilePhoneValue: String,
        customBannerEnabled: Bool,
        customProfileBackgroundEnabled: Bool,
        customProfileBackgroundForOthers: Bool,
        customProfileBackgroundForSettings: Bool,
        customProfileBackgroundFromAvatar: Bool = false,
        bottomBarScrollMode: Int32 = 0,
        ghostLastSeenTimestamp: Int32 = 0,
        chatPrivacyRules: [String: ShadowChatPrivacyRule] = [:],
        messageFilters: [ShadowMessageFilter] = [],
        messageFilterShowPlaceholder: Bool = true,
        shadowBannedPeerIds: [Int64] = [],
        updateChannelBeta: Bool = false
    ) {
        self.keepDeletedMessages = keepDeletedMessages
        self.keepDeletedSecretChatMessages = keepDeletedSecretChatMessages
        self.saveEditHistory = saveEditHistory
        self.showEditComparisonAction = showEditComparisonAction
        self.keepSelfDestructMedia = keepSelfDestructMedia
        self.ghostMode = ghostMode
        self.hideOnlineStatus = hideOnlineStatus
        self.ghostLastSeenTimestamp = max(0, ghostLastSeenTimestamp)
        self.hideTyping = hideTyping
        self.hideReadReceipts = hideReadReceipts
        self.hideStoryViews = hideStoryViews
        self.askBeforeStoryView = askBeforeStoryView
        self.sendViaScheduled = sendViaScheduled
        self.sendWithoutOnline = sendWithoutOnline
        self.showMessageSeconds = showMessageSeconds
        self.editedIndicatorAsPencil = editedIndicatorAsPencil
        self.editedIndicatorText = editedIndicatorText
        self.deletedIndicatorText = deletedIndicatorText
        self.regularEmojiFirst = regularEmojiFirst
        self.doubleTapToEdit = doubleTapToEdit
        self.showExactLastSeen = showExactLastSeen
        self.showExactLastSeenSeconds = showExactLastSeenSeconds
        self.wideChannelPosts = wideChannelPosts
        self.showExactViewCounts = showExactViewCounts
        self.showForwardCount = showForwardCount
        self.hideAllChatsFolder = hideAllChatsFolder
        self.disableStoryCameraSwipe = disableStoryCameraSwipe
        self.foldersAtBottom = foldersAtBottom
        self.hideBottomSearch = hideBottomSearch
        self.compactBottomBar = compactBottomBar
        self.bottomBarScrollMode = (0...3).contains(bottomBarScrollMode) ? bottomBarScrollMode : 0
        self.allowSaveRestrictedContent = allowSaveRestrictedContent
        self.roundVideoUseBackCamera = roundVideoUseBackCamera
        self.customVideoMessageSpeed = customVideoMessageSpeed
        self.showCameraTile = showCameraTile
        self.cameraTileLivePreview = cameraTileLivePreview
        self.cameraTileCompact = cameraTileCompact
        self.cameraTileNewCamera = cameraTileNewCamera
        self.confirmCalls = confirmCalls
        self.saveDestructingMedia = saveDestructingMedia
        self.saveAllIncomingMedia = saveAllIncomingMedia
        self.mediaAutoCleanInterval = mediaAutoCleanInterval
        self.attachmentSizeLimit = attachmentSizeLimit
        self.mediaAutoCleanKeepPinned = mediaAutoCleanKeepPinned
        self.mediaAutoCleanKeepChannels = mediaAutoCleanKeepChannels
        self.mediaAutoCleanKeepBots = mediaAutoCleanKeepBots
        self.editHistoryRetention = editHistoryRetention
        self.showProfileId = showProfileId
        self.showProfileDC = showProfileDC
        self.showRegistrationDate = showRegistrationDate
        self.hideOwnPhoneNumber = hideOwnPhoneNumber
        self.spoofProfileIdEnabled = spoofProfileIdEnabled
        self.spoofProfileIdValue = spoofProfileIdValue
        self.spoofProfileDcEnabled = spoofProfileDcEnabled
        self.spoofProfileDcValue = spoofProfileDcValue
        self.spoofProfilePhoneEnabled = spoofProfilePhoneEnabled
        self.spoofProfilePhoneValue = spoofProfilePhoneValue
        self.customBannerEnabled = customBannerEnabled
        self.customProfileBackgroundEnabled = customProfileBackgroundEnabled
        self.customProfileBackgroundForOthers = customProfileBackgroundForOthers
        self.customProfileBackgroundForSettings = customProfileBackgroundForSettings
        self.customProfileBackgroundFromAvatar = customProfileBackgroundFromAvatar
        self.chatPrivacyRules = chatPrivacyRules.filter { !$0.value.isDefault }
        self.messageFilters = ShadowMessageFilter.normalizingIds(messageFilters)
        self.messageFilterShowPlaceholder = messageFilterShowPlaceholder
        self.shadowBannedPeerIds = shadowBannedPeerIds
        self.updateChannelBeta = updateChannelBeta
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.messageScreenshot = try container.decodeIfPresent(ShadowMessageScreenshotSettings.self, forKey: "messageScreenshot") ?? ShadowMessageScreenshotSettings()
        self.preferUsernameForNonContacts = ((try container.decodeIfPresent(Int32.self, forKey: "preferUsernameForNonContacts")) ?? 0) != 0
        self.preferUsernameForBots = ((try container.decodeIfPresent(Int32.self, forKey: "preferUsernameForBots")) ?? 0) != 0
        if let records = try? container.decode([ShadowChatPrivacyRuleRecord].self, forKey: "chatPrivacyRulesV2") {
            var rules: [String: ShadowChatPrivacyRule] = [:]
            for record in records where !record.rule.isDefault {
                rules[record.peerId] = record.rule
            }
            self.chatPrivacyRules = rules
        } else if let legacyRules = try? container.decode([String: ShadowChatPrivacyRule].self, forKey: "chatPrivacyRules") {
            self.chatPrivacyRules = legacyRules.filter { !$0.value.isDefault }
        } else {
            self.chatPrivacyRules = [:]
        }
        if let filters = try? container.decode([ShadowMessageFilter].self, forKey: "messageFiltersV2") {
            self.messageFilters = ShadowMessageFilter.normalizingIds(filters)
        } else {
            // Before regex filters: comma-separated plain phrases.
            self.messageFilters = ShadowMessageFilter.migrated(phrases: (try? container.decodeIfPresent([String].self, forKey: "messageFilterPhrases")) ?? [])
        }
        self.messageFilterShowPlaceholder = ((try container.decodeIfPresent(Int32.self, forKey: "messageFilterShowPlaceholder")) ?? 1) != 0
        self.shadowBannedPeerIds = (try? container.decodeIfPresent([Int64].self, forKey: "shadowBannedPeerIdsV1")) ?? []
        self.spyExcludeBots = ((try container.decodeIfPresent(Int32.self, forKey: "spyExcludeBots")) ?? 1) != 0
        self.spyExcludedPeerIds = (try? container.decodeIfPresent([Int64].self, forKey: "spyExcludedPeerIds")) ?? []
        self.spyExcludeChannels = ((try container.decodeIfPresent(Int32.self, forKey: "spyExcludeChannels")) ?? 0) != 0
        self.spyExcludeGroups = ((try container.decodeIfPresent(Int32.self, forKey: "spyExcludeGroups")) ?? 0) != 0
        self.updateChannelBeta = ((try container.decodeIfPresent(Int32.self, forKey: "updateChannelBeta")) ?? 0) != 0
        self.hideStoriesBar = ((try container.decodeIfPresent(Int32.self, forKey: "hideStoriesBar")) ?? 0) != 0
        self.hideGiftButton = ((try container.decodeIfPresent(Int32.self, forKey: "hideGiftButton")) ?? 0) != 0
        self.hideGreetingSticker = ((try container.decodeIfPresent(Int32.self, forKey: "hideGreetingSticker")) ?? 0) != 0
        self.offerGhostBeforeStories = ((try container.decodeIfPresent(Int32.self, forKey: "offerGhostBeforeStories")) ?? 0) != 0
        self.hidePremiumBadges = ((try container.decodeIfPresent(Int32.self, forKey: "hidePremiumBadges")) ?? 0) != 0
        self.hideSponsoredMessages = ((try container.decodeIfPresent(Int32.self, forKey: "hideSponsoredMessages")) ?? 0) != 0
        self.adFilterChannels = ((try container.decodeIfPresent(Int32.self, forKey: "adFilterChannels")) ?? 1) != 0
        self.adFilterGroups = ((try container.decodeIfPresent(Int32.self, forKey: "adFilterGroups")) ?? 0) != 0
        self.adFilterForwarded = ((try container.decodeIfPresent(Int32.self, forKey: "adFilterForwarded")) ?? 0) != 0
        self.adHideCompletely = ((try container.decodeIfPresent(Int32.self, forKey: "adHideCompletely")) ?? 1) != 0
        self.showChatStreak = ((try container.decodeIfPresent(Int32.self, forKey: "showChatStreak")) ?? 1) != 0
        self.feedEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "feedEnabled")) ?? 0) != 0
        self.feedAutoplay = ((try container.decodeIfPresent(Int32.self, forKey: "feedAutoplay")) ?? 1) != 0
        self.feedShowFolders = ((try container.decodeIfPresent(Int32.self, forKey: "feedShowFolders")) ?? 0) != 0
        self.feedIncludeMuted = ((try container.decodeIfPresent(Int32.self, forKey: "feedIncludeMuted")) ?? 1) != 0
        self.feedIncludeArchived = ((try container.decodeIfPresent(Int32.self, forKey: "feedIncludeArchived")) ?? 0) != 0
        self.feedMarkRead = ((try container.decodeIfPresent(Int32.self, forKey: "feedMarkRead")) ?? 1) != 0
        self.feedPosition = ShadowFeed.Position.normalized((try container.decodeIfPresent(Int32.self, forKey: "feedPosition")) ?? 1).rawValue
        self.chatStatsCountDeleted = ((try container.decodeIfPresent(Int32.self, forKey: "chatStatsCountDeleted")) ?? 1) != 0
        self.unlimitedPinnedChats = ((try container.decodeIfPresent(Int32.self, forKey: "unlimitedPinnedChats")) ?? 1) != 0
        self.localVoiceTranscription = ((try container.decodeIfPresent(Int32.self, forKey: "localVoiceTranscription")) ?? 1) != 0
        self.voiceTimeFormat = ShadowVoiceTime.normalized((try container.decodeIfPresent(Int32.self, forKey: "voiceTimeFormat")) ?? 0)
        self.voiceTimeRoundVideos = ((try container.decodeIfPresent(Int32.self, forKey: "voiceTimeRoundVideos")) ?? 1) != 0
        self.voiceTimeInPlayer = ((try container.decodeIfPresent(Int32.self, forKey: "voiceTimeInPlayer")) ?? 0) != 0
        self.replyTimecode = ((try container.decodeIfPresent(Int32.self, forKey: "replyTimecode")) ?? 0) != 0
        self.replyTimecodeMode = ShadowReplyTimecode.normalizedMode((try container.decodeIfPresent(Int32.self, forKey: "replyTimecodeMode")) ?? ShadowReplyTimecode.modeAsk)
        self.chatVoiceSpeed = ((try container.decodeIfPresent(Int32.self, forKey: "chatVoiceSpeed")) ?? 0) != 0
        self.quickReplyTemplates = (try container.decodeIfPresent([String].self, forKey: "quickReplyTemplates")) ?? []
        if let headerButtons = try? container.decodeIfPresent(ShadowHeaderButtons.self, forKey: "headerButtonsV1") {
            self.headerButtons = headerButtons.normalized()
        } else {
            self.headerButtons = .stock
        }
        self.monochromeSettingsIcons = ((try container.decodeIfPresent(Int32.self, forKey: "monochromeSettingsIcons")) ?? 0) != 0
        self.compactChatList = ((try container.decodeIfPresent(Int32.self, forKey: "compactChatList")) ?? 0) != 0
        self.chatBannersEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "chatBannersEnabled")) ?? 0) != 0
        self.businessBotPinned = ((try container.decodeIfPresent(Int32.self, forKey: "businessBotPinned")) ?? 1) != 0
        self.businessBotPinnedLayout = ShadowBusinessBotPanel.Layout.normalized((try container.decodeIfPresent(Int32.self, forKey: "businessBotPinnedLayout")) ?? 0).rawValue
        self.businessBotPinnedFirst = ((try container.decodeIfPresent(Int32.self, forKey: "businessBotPinnedFirst")) ?? 0) != 0
        self.businessBotPinnedCompact = ((try container.decodeIfPresent(Int32.self, forKey: "businessBotPinnedCompact")) ?? 0) != 0
        self.silentSend = ((try container.decodeIfPresent(Int32.self, forKey: "silentSend")) ?? 0) != 0
        self.silentSendMode = ShadowSilentSend.normalizedMode((try container.decodeIfPresent(Int32.self, forKey: "silentSendMode")) ?? ShadowSilentSend.modeAlways)
        self.silentSendFrom = ShadowSilentSend.normalizedMinute((try container.decodeIfPresent(Int32.self, forKey: "silentSendFrom")) ?? ShadowSilentSend.defaultFrom)
        self.silentSendTo = ShadowSilentSend.normalizedMinute((try container.decodeIfPresent(Int32.self, forKey: "silentSendTo")) ?? ShadowSilentSend.defaultTo)
        self.mediaSendQuality = ShadowMediaSendQuality.normalized((try container.decodeIfPresent(Int32.self, forKey: "mediaSendQuality")) ?? ShadowMediaSendQuality.stock)
        self.mediaUploadAccelerator = ((try container.decodeIfPresent(Int32.self, forKey: "mediaUploadAccelerator")) ?? 0) != 0
        self.unlimitedFavorites = ((try container.decodeIfPresent(Int32.self, forKey: "unlimitedFavorites")) ?? 1) != 0
        self.localChatTranslation = ((try container.decodeIfPresent(Int32.self, forKey: "localChatTranslation")) ?? 1) != 0
        self.paperclipMenu = ((try container.decodeIfPresent(Int32.self, forKey: "paperclipMenu")) ?? 0) != 0
        self.paperclipActions = ShadowPaperclip.normalizedActions((try container.decodeIfPresent(String.self, forKey: "paperclipActions")) ?? ShadowPaperclip.defaultActions)
        self.paperclipPrankImitation = ((try container.decodeIfPresent(Int32.self, forKey: "paperclipPrankImitation")) ?? 1) != 0
        self.paperclipPrankSeconds = ShadowPaperclip.normalizedPrankSeconds((try container.decodeIfPresent(Int32.self, forKey: "paperclipPrankSeconds")) ?? ShadowPaperclip.defaultPrankSeconds)
        self.paperclipPrankSendSeconds = ShadowPaperclip.normalizedPrankSendSeconds((try container.decodeIfPresent(Int32.self, forKey: "paperclipPrankSendSeconds")) ?? ShadowPaperclip.defaultPrankSendSeconds)
        self.inputToolbar = ((try container.decodeIfPresent(Int32.self, forKey: "inputToolbar")) ?? 1) != 0
        self.inputToolbarButtons = ShadowInputToolbar.normalizedButtons((try container.decodeIfPresent(String.self, forKey: "inputToolbarButtons")) ?? ShadowInputToolbar.defaultButtons)
        self.inputTranslateTemplates = ShadowInputTranslation.normalizedTemplates((try container.decodeIfPresent(String.self, forKey: "inputTranslateTemplates")) ?? ShadowInputTranslation.defaultTemplates)
        self.onlineHistory = ((try container.decodeIfPresent(Int32.self, forKey: "onlineHistory")) ?? 0) != 0
        self.onlineHistorySelectedOnly = ((try container.decodeIfPresent(Int32.self, forKey: "onlineHistorySelectedOnly")) ?? 0) != 0
        self.onlineHistoryPeerIds = (try? container.decodeIfPresent([Int64].self, forKey: "onlineHistoryPeerIds")) ?? []
        self.activityOnline = ((try container.decodeIfPresent(Int32.self, forKey: "activityOnline")) ?? 0) != 0
        self.activityOnlineDuration = ShadowActivityOnline.normalized((try container.decodeIfPresent(Int32.self, forKey: "activityOnlineDuration")) ?? ShadowActivityOnline.defaultChoice)
        self.saveViewedStories = ((try container.decodeIfPresent(Int32.self, forKey: "saveViewedStories")) ?? 0) != 0
        self.settingsIconBackgroundColor = ((try container.decodeIfPresent(Int32.self, forKey: "settingsIconBackgroundColor")) ?? 0x1C1C1E) & 0xFFFFFF
        self.settingsIconGlyphColor = ((try container.decodeIfPresent(Int32.self, forKey: "settingsIconGlyphColor")) ?? 0xFFFFFF) & 0xFFFFFF
        self.keepDeletedMessages = ((try container.decodeIfPresent(Int32.self, forKey: "keepDeletedMessages")) ?? 1) != 0
        self.keepDeletedSecretChatMessages = ((try container.decodeIfPresent(Int32.self, forKey: "keepDeletedSecretChatMessages")) ?? 0) != 0
        self.saveEditHistory = ((try container.decodeIfPresent(Int32.self, forKey: "saveEditHistory")) ?? 1) != 0
        self.showEditComparisonAction = ((try container.decodeIfPresent(Int32.self, forKey: "showEditComparisonAction")) ?? 0) != 0
        self.keepSelfDestructMedia = ((try container.decodeIfPresent(Int32.self, forKey: "keepSelfDestructMedia")) ?? 1) != 0
        self.ghostMode = ((try container.decodeIfPresent(Int32.self, forKey: "ghostMode")) ?? 0) != 0
        self.ghostAccountMode = ShadowGhostAccountMode(rawValue: (try container.decodeIfPresent(Int32.self, forKey: "ghostAccountMode")) ?? 0) ?? .manual
        self.hideOnlineStatus = ((try container.decodeIfPresent(Int32.self, forKey: "hideOnlineStatus")) ?? 0) != 0
        self.ghostLastSeenTimestamp = max(0, (try container.decodeIfPresent(Int32.self, forKey: "ghostLastSeenTimestamp")) ?? 0)
        self.hideTyping = ((try container.decodeIfPresent(Int32.self, forKey: "hideTyping")) ?? 0) != 0
        self.hideReadReceipts = ((try container.decodeIfPresent(Int32.self, forKey: "hideReadReceipts")) ?? 0) != 0
        self.hideStoryViews = ((try container.decodeIfPresent(Int32.self, forKey: "hideStoryViews")) ?? 0) != 0
        self.askBeforeStoryView = ((try container.decodeIfPresent(Int32.self, forKey: "askBeforeStoryView")) ?? 0) != 0
        self.sendViaScheduled = ((try container.decodeIfPresent(Int32.self, forKey: "sendViaScheduled")) ?? 0) != 0
        self.sendWithoutOnline = ((try container.decodeIfPresent(Int32.self, forKey: "sendWithoutOnline")) ?? 0) != 0
        self.showMessageSeconds = ((try container.decodeIfPresent(Int32.self, forKey: "showMessageSeconds")) ?? 0) != 0
        self.editedIndicatorAsPencil = ((try container.decodeIfPresent(Int32.self, forKey: "editedIndicatorAsPencil")) ?? 1) != 0
        self.editedIndicatorText = (try container.decodeIfPresent(String.self, forKey: "editedIndicatorText")) ?? ""
        self.deletedIndicatorText = (try container.decodeIfPresent(String.self, forKey: "deletedIndicatorText")) ?? ""
        self.regularEmojiFirst = ((try container.decodeIfPresent(Int32.self, forKey: "regularEmojiFirst")) ?? 0) != 0
        self.doubleTapToEdit = ((try container.decodeIfPresent(Int32.self, forKey: "doubleTapToEdit")) ?? 0) != 0
        self.showExactLastSeen = ((try container.decodeIfPresent(Int32.self, forKey: "showExactLastSeen")) ?? 0) != 0
        self.showExactLastSeenSeconds = ((try container.decodeIfPresent(Int32.self, forKey: "showExactLastSeenSeconds")) ?? 0) != 0
        self.wideChannelPosts = ((try container.decodeIfPresent(Int32.self, forKey: "wideChannelPosts")) ?? 0) != 0
        self.showExactViewCounts = ((try container.decodeIfPresent(Int32.self, forKey: "showExactViewCounts")) ?? 0) != 0
        self.showForwardCount = ((try container.decodeIfPresent(Int32.self, forKey: "showForwardCount")) ?? 0) != 0
        self.hideAllChatsFolder = ((try container.decodeIfPresent(Int32.self, forKey: "hideAllChatsFolder")) ?? 0) != 0
        self.disableStoryCameraSwipe = ((try container.decodeIfPresent(Int32.self, forKey: "disableStoryCameraSwipe")) ?? 0) != 0
        self.foldersAtBottom = ((try container.decodeIfPresent(Int32.self, forKey: "foldersAtBottom")) ?? 0) != 0
        self.hideOtherAccountsSettingsBadge = ((try container.decodeIfPresent(Int32.self, forKey: "hideOtherAccountsSettingsBadge")) ?? 0) != 0
        self.hideBottomSearch = ((try container.decodeIfPresent(Int32.self, forKey: "hideBottomSearch")) ?? 0) != 0
        self.compactBottomBar = ((try container.decodeIfPresent(Int32.self, forKey: "compactBottomBar")) ?? 0) != 0
        let bottomBarScrollMode = try container.decodeIfPresent(Int32.self, forKey: "bottomBarScrollMode") ?? 0
        self.bottomBarScrollMode = (0...3).contains(bottomBarScrollMode) ? bottomBarScrollMode : 0
        self.allowSaveRestrictedContent = ((try container.decodeIfPresent(Int32.self, forKey: "allowSaveRestrictedContent")) ?? 1) != 0
        self.roundVideoUseBackCamera = ((try container.decodeIfPresent(Int32.self, forKey: "roundVideoUseBackCamera")) ?? 0) != 0
        self.customVideoMessageSpeed = ((try container.decodeIfPresent(Int32.self, forKey: "customVideoMessageSpeed")) ?? 0) != 0
        self.showCameraTile = ((try container.decodeIfPresent(Int32.self, forKey: "showCameraTile")) ?? 1) != 0
        self.cameraTileLivePreview = ((try container.decodeIfPresent(Int32.self, forKey: "cameraTileLivePreview")) ?? 1) != 0
        self.cameraTileCompact = ((try container.decodeIfPresent(Int32.self, forKey: "cameraTileCompact")) ?? 0) != 0
        self.cameraTileNewCamera = ((try container.decodeIfPresent(Int32.self, forKey: "cameraTileNewCamera")) ?? 0) != 0
        self.confirmCalls = ((try container.decodeIfPresent(Int32.self, forKey: "confirmCalls")) ?? 0) != 0
        self.saveDestructingMedia = ((try container.decodeIfPresent(Int32.self, forKey: "saveDestructingMedia")) ?? 1) != 0
        self.saveAllIncomingMedia = ((try container.decodeIfPresent(Int32.self, forKey: "saveAllIncomingMedia")) ?? 0) != 0
        self.mediaAutoCleanInterval = (try container.decodeIfPresent(Int32.self, forKey: "mediaAutoCleanInterval")) ?? 0
        self.attachmentSizeLimit = (try container.decodeIfPresent(Int64.self, forKey: "attachmentSizeLimit")) ?? 0
        self.mediaAutoCleanKeepPinned = ((try container.decodeIfPresent(Int32.self, forKey: "mediaAutoCleanKeepPinned")) ?? 1) != 0
        self.mediaAutoCleanKeepChannels = ((try container.decodeIfPresent(Int32.self, forKey: "mediaAutoCleanKeepChannels")) ?? 0) != 0
        self.mediaAutoCleanKeepBots = ((try container.decodeIfPresent(Int32.self, forKey: "mediaAutoCleanKeepBots")) ?? 0) != 0
        self.editHistoryRetention = ShadowEditHistoryRetention.normalized((try container.decodeIfPresent(Int32.self, forKey: "editHistoryRetention")) ?? ShadowEditHistoryRetention.followDeleted)
        self.showProfileId = ((try container.decodeIfPresent(Int32.self, forKey: "showProfileId")) ?? 1) != 0
        self.showProfileDC = ((try container.decodeIfPresent(Int32.self, forKey: "showProfileDC")) ?? 1) != 0
        self.showRegistrationDate = ((try container.decodeIfPresent(Int32.self, forKey: "showRegistrationDate")) ?? 1) != 0
        self.hideOwnPhoneNumber = ((try container.decodeIfPresent(Int32.self, forKey: "hideOwnPhoneNumber")) ?? 0) != 0
        self.spoofProfileIdEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "spoofProfileIdEnabled")) ?? 0) != 0
        self.spoofProfileIdValue = (try container.decodeIfPresent(String.self, forKey: "spoofProfileIdValue")) ?? ""
        self.spoofProfileDcEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "spoofProfileDcEnabled")) ?? 0) != 0
        self.spoofProfileDcValue = (try container.decodeIfPresent(String.self, forKey: "spoofProfileDcValue")) ?? ""
        self.spoofProfilePhoneEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "spoofProfilePhoneEnabled")) ?? 0) != 0
        self.spoofProfilePhoneValue = (try container.decodeIfPresent(String.self, forKey: "spoofProfilePhoneValue")) ?? ""
        self.customBannerEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "customBannerEnabled")) ?? 0) != 0
        self.customProfileBackgroundEnabled = ((try container.decodeIfPresent(Int32.self, forKey: "customProfileBackgroundEnabled")) ?? 0) != 0
        self.customProfileBackgroundForOthers = ((try container.decodeIfPresent(Int32.self, forKey: "customProfileBackgroundForOthers")) ?? 0) != 0
        self.customProfileBackgroundForSettings = ((try container.decodeIfPresent(Int32.self, forKey: "customProfileBackgroundForSettings")) ?? 0) != 0
        self.customProfileBackgroundFromAvatar = ((try container.decodeIfPresent(Int32.self, forKey: "customProfileBackgroundFromAvatar")) ?? 0) != 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.messageScreenshot, forKey: "messageScreenshot")
        try container.encode((self.preferUsernameForNonContacts ? 1 : 0) as Int32, forKey: "preferUsernameForNonContacts")
        try container.encode((self.preferUsernameForBots ? 1 : 0) as Int32, forKey: "preferUsernameForBots")
        let privacyRecords = self.chatPrivacyRules
            .filter { !$0.value.isDefault }
            .map { ShadowChatPrivacyRuleRecord(peerId: $0.key, rule: $0.value) }
            .sorted { $0.peerId < $1.peerId }
        try container.encode(privacyRecords, forKey: "chatPrivacyRulesV2")
        try container.encode(self.messageFilters, forKey: "messageFiltersV2")
        try container.encode((self.messageFilterShowPlaceholder ? 1 : 0) as Int32, forKey: "messageFilterShowPlaceholder")
        try container.encode(self.shadowBannedPeerIds, forKey: "shadowBannedPeerIdsV1")
        try container.encode((self.spyExcludeBots ? 1 : 0) as Int32, forKey: "spyExcludeBots")
        try container.encode(self.spyExcludedPeerIds, forKey: "spyExcludedPeerIds")
        try container.encode((self.spyExcludeChannels ? 1 : 0) as Int32, forKey: "spyExcludeChannels")
        try container.encode((self.spyExcludeGroups ? 1 : 0) as Int32, forKey: "spyExcludeGroups")
        try container.encode((self.updateChannelBeta ? 1 : 0) as Int32, forKey: "updateChannelBeta")
        try container.encode((self.hideStoriesBar ? 1 : 0) as Int32, forKey: "hideStoriesBar")
        try container.encode((self.hideGiftButton ? 1 : 0) as Int32, forKey: "hideGiftButton")
        try container.encode((self.hideGreetingSticker ? 1 : 0) as Int32, forKey: "hideGreetingSticker")
        try container.encode((self.offerGhostBeforeStories ? 1 : 0) as Int32, forKey: "offerGhostBeforeStories")
        try container.encode((self.hidePremiumBadges ? 1 : 0) as Int32, forKey: "hidePremiumBadges")
        try container.encode((self.hideSponsoredMessages ? 1 : 0) as Int32, forKey: "hideSponsoredMessages")
        try container.encode((self.adFilterChannels ? 1 : 0) as Int32, forKey: "adFilterChannels")
        try container.encode((self.adFilterGroups ? 1 : 0) as Int32, forKey: "adFilterGroups")
        try container.encode((self.adFilterForwarded ? 1 : 0) as Int32, forKey: "adFilterForwarded")
        try container.encode((self.adHideCompletely ? 1 : 0) as Int32, forKey: "adHideCompletely")
        try container.encode((self.showChatStreak ? 1 : 0) as Int32, forKey: "showChatStreak")
        try container.encode((self.feedEnabled ? 1 : 0) as Int32, forKey: "feedEnabled")
        try container.encode((self.feedAutoplay ? 1 : 0) as Int32, forKey: "feedAutoplay")
        try container.encode((self.feedShowFolders ? 1 : 0) as Int32, forKey: "feedShowFolders")
        try container.encode((self.feedIncludeMuted ? 1 : 0) as Int32, forKey: "feedIncludeMuted")
        try container.encode((self.feedIncludeArchived ? 1 : 0) as Int32, forKey: "feedIncludeArchived")
        try container.encode((self.feedMarkRead ? 1 : 0) as Int32, forKey: "feedMarkRead")
        try container.encode(self.feedPosition, forKey: "feedPosition")
        try container.encode((self.chatStatsCountDeleted ? 1 : 0) as Int32, forKey: "chatStatsCountDeleted")
        try container.encode((self.unlimitedPinnedChats ? 1 : 0) as Int32, forKey: "unlimitedPinnedChats")
        try container.encode((self.localVoiceTranscription ? 1 : 0) as Int32, forKey: "localVoiceTranscription")
        try container.encode(self.voiceTimeFormat, forKey: "voiceTimeFormat")
        try container.encode((self.voiceTimeRoundVideos ? 1 : 0) as Int32, forKey: "voiceTimeRoundVideos")
        try container.encode((self.voiceTimeInPlayer ? 1 : 0) as Int32, forKey: "voiceTimeInPlayer")
        try container.encode((self.replyTimecode ? 1 : 0) as Int32, forKey: "replyTimecode")
        try container.encode(self.replyTimecodeMode, forKey: "replyTimecodeMode")
        try container.encode((self.chatVoiceSpeed ? 1 : 0) as Int32, forKey: "chatVoiceSpeed")
        try container.encode(self.quickReplyTemplates, forKey: "quickReplyTemplates")
        try container.encode(self.headerButtons, forKey: "headerButtonsV1")
        try container.encode((self.monochromeSettingsIcons ? 1 : 0) as Int32, forKey: "monochromeSettingsIcons")
        try container.encode((self.compactChatList ? 1 : 0) as Int32, forKey: "compactChatList")
        try container.encode((self.chatBannersEnabled ? 1 : 0) as Int32, forKey: "chatBannersEnabled")
        try container.encode((self.businessBotPinned ? 1 : 0) as Int32, forKey: "businessBotPinned")
        try container.encode(self.businessBotPinnedLayout, forKey: "businessBotPinnedLayout")
        try container.encode((self.businessBotPinnedFirst ? 1 : 0) as Int32, forKey: "businessBotPinnedFirst")
        try container.encode((self.businessBotPinnedCompact ? 1 : 0) as Int32, forKey: "businessBotPinnedCompact")
        try container.encode((self.silentSend ? 1 : 0) as Int32, forKey: "silentSend")
        try container.encode(self.silentSendMode, forKey: "silentSendMode")
        try container.encode(self.silentSendFrom, forKey: "silentSendFrom")
        try container.encode(self.silentSendTo, forKey: "silentSendTo")
        try container.encode(self.mediaSendQuality, forKey: "mediaSendQuality")
        try container.encode((self.mediaUploadAccelerator ? 1 : 0) as Int32, forKey: "mediaUploadAccelerator")
        try container.encode((self.unlimitedFavorites ? 1 : 0) as Int32, forKey: "unlimitedFavorites")
        try container.encode((self.localChatTranslation ? 1 : 0) as Int32, forKey: "localChatTranslation")
        try container.encode((self.paperclipMenu ? 1 : 0) as Int32, forKey: "paperclipMenu")
        try container.encode(self.paperclipActions, forKey: "paperclipActions")
        try container.encode((self.paperclipPrankImitation ? 1 : 0) as Int32, forKey: "paperclipPrankImitation")
        try container.encode(self.paperclipPrankSeconds, forKey: "paperclipPrankSeconds")
        try container.encode(self.paperclipPrankSendSeconds, forKey: "paperclipPrankSendSeconds")
        try container.encode((self.inputToolbar ? 1 : 0) as Int32, forKey: "inputToolbar")
        try container.encode(self.inputToolbarButtons, forKey: "inputToolbarButtons")
        try container.encode(self.inputTranslateTemplates, forKey: "inputTranslateTemplates")
        try container.encode((self.onlineHistory ? 1 : 0) as Int32, forKey: "onlineHistory")
        try container.encode((self.onlineHistorySelectedOnly ? 1 : 0) as Int32, forKey: "onlineHistorySelectedOnly")
        try container.encode(self.onlineHistoryPeerIds, forKey: "onlineHistoryPeerIds")
        try container.encode((self.activityOnline ? 1 : 0) as Int32, forKey: "activityOnline")
        try container.encode(self.activityOnlineDuration, forKey: "activityOnlineDuration")
        try container.encode((self.saveViewedStories ? 1 : 0) as Int32, forKey: "saveViewedStories")
        try container.encode(self.settingsIconBackgroundColor, forKey: "settingsIconBackgroundColor")
        try container.encode(self.settingsIconGlyphColor, forKey: "settingsIconGlyphColor")
        try container.encode((self.keepDeletedMessages ? 1 : 0) as Int32, forKey: "keepDeletedMessages")
        try container.encode((self.keepDeletedSecretChatMessages ? 1 : 0) as Int32, forKey: "keepDeletedSecretChatMessages")
        try container.encode((self.saveEditHistory ? 1 : 0) as Int32, forKey: "saveEditHistory")
        try container.encode((self.showEditComparisonAction ? 1 : 0) as Int32, forKey: "showEditComparisonAction")
        try container.encode((self.keepSelfDestructMedia ? 1 : 0) as Int32, forKey: "keepSelfDestructMedia")
        try container.encode((self.ghostMode ? 1 : 0) as Int32, forKey: "ghostMode")
        try container.encode(self.ghostAccountMode.rawValue, forKey: "ghostAccountMode")
        try container.encode((self.hideOnlineStatus ? 1 : 0) as Int32, forKey: "hideOnlineStatus")
        try container.encode(self.ghostLastSeenTimestamp, forKey: "ghostLastSeenTimestamp")
        try container.encode((self.hideTyping ? 1 : 0) as Int32, forKey: "hideTyping")
        try container.encode((self.hideReadReceipts ? 1 : 0) as Int32, forKey: "hideReadReceipts")
        try container.encode((self.hideStoryViews ? 1 : 0) as Int32, forKey: "hideStoryViews")
        try container.encode((self.askBeforeStoryView ? 1 : 0) as Int32, forKey: "askBeforeStoryView")
        try container.encode((self.sendViaScheduled ? 1 : 0) as Int32, forKey: "sendViaScheduled")
        try container.encode((self.sendWithoutOnline ? 1 : 0) as Int32, forKey: "sendWithoutOnline")
        try container.encode((self.showMessageSeconds ? 1 : 0) as Int32, forKey: "showMessageSeconds")
        try container.encode((self.editedIndicatorAsPencil ? 1 : 0) as Int32, forKey: "editedIndicatorAsPencil")
        try container.encode(self.editedIndicatorText, forKey: "editedIndicatorText")
        try container.encode(self.deletedIndicatorText, forKey: "deletedIndicatorText")
        try container.encode((self.regularEmojiFirst ? 1 : 0) as Int32, forKey: "regularEmojiFirst")
        try container.encode((self.doubleTapToEdit ? 1 : 0) as Int32, forKey: "doubleTapToEdit")
        try container.encode((self.showExactLastSeen ? 1 : 0) as Int32, forKey: "showExactLastSeen")
        try container.encode((self.showExactLastSeenSeconds ? 1 : 0) as Int32, forKey: "showExactLastSeenSeconds")
        try container.encode((self.wideChannelPosts ? 1 : 0) as Int32, forKey: "wideChannelPosts")
        try container.encode((self.showExactViewCounts ? 1 : 0) as Int32, forKey: "showExactViewCounts")
        try container.encode((self.showForwardCount ? 1 : 0) as Int32, forKey: "showForwardCount")
        try container.encode((self.hideAllChatsFolder ? 1 : 0) as Int32, forKey: "hideAllChatsFolder")
        try container.encode((self.disableStoryCameraSwipe ? 1 : 0) as Int32, forKey: "disableStoryCameraSwipe")
        try container.encode((self.foldersAtBottom ? 1 : 0) as Int32, forKey: "foldersAtBottom")
        try container.encode((self.hideOtherAccountsSettingsBadge ? 1 : 0) as Int32, forKey: "hideOtherAccountsSettingsBadge")
        try container.encode((self.hideBottomSearch ? 1 : 0) as Int32, forKey: "hideBottomSearch")
        try container.encode((self.compactBottomBar ? 1 : 0) as Int32, forKey: "compactBottomBar")
        try container.encode(self.bottomBarScrollMode, forKey: "bottomBarScrollMode")
        try container.encode((self.allowSaveRestrictedContent ? 1 : 0) as Int32, forKey: "allowSaveRestrictedContent")
        try container.encode((self.roundVideoUseBackCamera ? 1 : 0) as Int32, forKey: "roundVideoUseBackCamera")
        try container.encode((self.customVideoMessageSpeed ? 1 : 0) as Int32, forKey: "customVideoMessageSpeed")
        try container.encode((self.showCameraTile ? 1 : 0) as Int32, forKey: "showCameraTile")
        try container.encode((self.cameraTileLivePreview ? 1 : 0) as Int32, forKey: "cameraTileLivePreview")
        try container.encode((self.cameraTileCompact ? 1 : 0) as Int32, forKey: "cameraTileCompact")
        try container.encode((self.cameraTileNewCamera ? 1 : 0) as Int32, forKey: "cameraTileNewCamera")
        try container.encode((self.confirmCalls ? 1 : 0) as Int32, forKey: "confirmCalls")
        try container.encode((self.saveDestructingMedia ? 1 : 0) as Int32, forKey: "saveDestructingMedia")
        try container.encode((self.saveAllIncomingMedia ? 1 : 0) as Int32, forKey: "saveAllIncomingMedia")
        try container.encode(self.mediaAutoCleanInterval, forKey: "mediaAutoCleanInterval")
        try container.encode(self.attachmentSizeLimit, forKey: "attachmentSizeLimit")
        try container.encode((self.mediaAutoCleanKeepPinned ? 1 : 0) as Int32, forKey: "mediaAutoCleanKeepPinned")
        try container.encode((self.mediaAutoCleanKeepChannels ? 1 : 0) as Int32, forKey: "mediaAutoCleanKeepChannels")
        try container.encode((self.mediaAutoCleanKeepBots ? 1 : 0) as Int32, forKey: "mediaAutoCleanKeepBots")
        try container.encode(self.editHistoryRetention, forKey: "editHistoryRetention")
        try container.encode((self.showProfileId ? 1 : 0) as Int32, forKey: "showProfileId")
        try container.encode((self.showProfileDC ? 1 : 0) as Int32, forKey: "showProfileDC")
        try container.encode((self.showRegistrationDate ? 1 : 0) as Int32, forKey: "showRegistrationDate")
        try container.encode((self.hideOwnPhoneNumber ? 1 : 0) as Int32, forKey: "hideOwnPhoneNumber")
        try container.encode((self.spoofProfileIdEnabled ? 1 : 0) as Int32, forKey: "spoofProfileIdEnabled")
        try container.encode(self.spoofProfileIdValue, forKey: "spoofProfileIdValue")
        try container.encode((self.spoofProfileDcEnabled ? 1 : 0) as Int32, forKey: "spoofProfileDcEnabled")
        try container.encode(self.spoofProfileDcValue, forKey: "spoofProfileDcValue")
        try container.encode((self.spoofProfilePhoneEnabled ? 1 : 0) as Int32, forKey: "spoofProfilePhoneEnabled")
        try container.encode(self.spoofProfilePhoneValue, forKey: "spoofProfilePhoneValue")
        try container.encode((self.customBannerEnabled ? 1 : 0) as Int32, forKey: "customBannerEnabled")
        try container.encode((self.customProfileBackgroundEnabled ? 1 : 0) as Int32, forKey: "customProfileBackgroundEnabled")
        try container.encode((self.customProfileBackgroundForOthers ? 1 : 0) as Int32, forKey: "customProfileBackgroundForOthers")
        try container.encode((self.customProfileBackgroundForSettings ? 1 : 0) as Int32, forKey: "customProfileBackgroundForSettings")
        try container.encode((self.customProfileBackgroundFromAvatar ? 1 : 0) as Int32, forKey: "customProfileBackgroundFromAvatar")
    }
}

extension AyuGramSettings {
    // Display-only override for the profile numeric ID. Returns the spoofed
    // string when enabled and non-empty, otherwise the real id as a string.
    // NEVER used for anything but rendering.
    public func effectiveProfileIdForDisplay(realId: Int64) -> String {
        if self.spoofProfileIdEnabled {
            let trimmed = self.spoofProfileIdValue.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "\(realId)"
    }

    // Display-only override for the profile data-center number.
    public func effectiveProfileDcForDisplay(realDc: Int) -> String {
        if self.spoofProfileDcEnabled {
            let trimmed = self.spoofProfileDcValue.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "\(realDc)"
    }

    // Returns spoofed raw phone digits (no plus) when enabled and non-empty, so
    // the caller can run them through the normal phone formatter. Returns nil to
    // mean "use the real number". Display-only.
    public func spoofedPhoneDigitsForDisplay() -> String? {
        if self.spoofProfilePhoneEnabled {
            let trimmed = self.spoofProfilePhoneValue.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }
}

// MARK: - Account-scoped snapshots and the active UI projection
//
// Every loaded account has background operations. Their preference reads must
// never select the settings used by the visible UI. Keep independent snapshots
// for synchronous consumers, and let the root controller explicitly own the
// legacy process-wide UI value and the low-level tab-bar bridge.
private let ayuGramSettingsStateLock = NSLock()
private var ayuGramSettingsAccountValues: [AccountRecordId: AyuGramSettings] = [:]
private var ayuGramSettingsMediaAccounts: [String: AccountRecordId] = [:]
private var ayuGramSettingsActiveAccountId: AccountRecordId?
private var ayuGramSettingsStateValue = AyuGramSettings.defaultSettings

// The old unscoped mirror may belong to any background account. Do not migrate
// it into another account: Postbox remains authoritative on the first launch
// after upgrading, then each account has its own synchronous cold-start mirror.
private func ayuSettingsMirrorKey(accountId: AccountRecordId) -> String {
    return "shadow.settingsMirror.account.\(accountId.int64)"
}

// Called with ayuGramSettingsStateLock held.
private func cachedAyuGramSettings(accountId: AccountRecordId) -> AyuGramSettings {
    if let value = ayuGramSettingsAccountValues[accountId] {
        return value
    }
    let settings: AyuGramSettings
    if let data = UserDefaults.standard.data(forKey: ayuSettingsMirrorKey(accountId: accountId)),
       let restored = try? JSONDecoder().decode(AyuGramSettings.self, from: data) {
        settings = restored
    } else {
        settings = AyuGramSettings.defaultSettings
    }
    ayuGramSettingsAccountValues[accountId] = settings
    return settings
}

/// Synchronous settings for legacy render paths in the active account's UI.
/// Background work must use a transaction or an account-scoped snapshot instead.
public var ayuGramSettingsCurrent: AyuGramSettings {
    ayuGramSettingsStateLock.lock()
    defer { ayuGramSettingsStateLock.unlock() }
    return shadowDisguiseMasked(ayuGramSettingsStateValue)
}

/// How long a user who hides their last seen shows as online after their last
/// seen activity, for the visible account's UI (`ShadowActivityOnline`).
public func shadowActivityOnlineWindow() -> Int32 {
    ayuGramSettingsStateLock.lock()
    let enabled = ayuGramSettingsStateValue.activityOnline
    let choice = ayuGramSettingsStateValue.activityOnlineDuration
    ayuGramSettingsStateLock.unlock()
    return ShadowActivityOnline.window(enabled: enabled && !ShadowDisguise.shared.isFull, choice: choice)
}

private func shadowActivityOnlineEnabled() -> Bool {
    ayuGramSettingsStateLock.lock()
    let enabled = ayuGramSettingsStateValue.activityOnline
    ayuGramSettingsStateLock.unlock()
    return enabled && !ShadowDisguise.shared.isFull
}

/// The chat list's online dot ignores last seen activity upstream (it passes 0);
/// with «В сети по активности» on it keeps it.
public func shadowChatListLastActivity(_ lastActivity: Int32) -> Int32 {
    return shadowActivityOnlineEnabled() ? lastActivity : 0
}

/// Returns this account's last known settings without opening a transaction.
public func currentAyuGramSettings(accountId: AccountRecordId) -> AyuGramSettings {
    ayuGramSettingsStateLock.lock()
    defer { ayuGramSettingsStateLock.unlock() }
    return shadowDisguiseMasked(cachedAyuGramSettings(accountId: accountId))
}

/// For media hooks that cannot open a nested Postbox transaction. An unknown
/// MediaBox must not borrow the visible account's privacy/media settings.
public func currentAyuGramSettings(mediaBox: MediaBox) -> AyuGramSettings {
    ayuGramSettingsStateLock.lock()
    defer { ayuGramSettingsStateLock.unlock() }
    guard let accountId = ayuGramSettingsMediaAccounts[mediaBox.basePath] else {
        if ShadowDisguise.shared.isFull {
            return AyuGramSettings.vanillaSettings
        }
        return AyuGramSettings.defaultSettings
    }
    return shadowDisguiseMasked(cachedAyuGramSettings(accountId: accountId))
}

/// Select the account whose UI is being constructed, before creating its views.
/// UI projection writes run on main, including all three tab-bar defaults, so
/// layout cannot observe a mixture of two different settings emissions.
public func activateAyuGramSettings(accountId: AccountRecordId) {
    precondition(Thread.isMainThread)
    ayuGramSettingsStateLock.lock()
    let settings = cachedAyuGramSettings(accountId: accountId)
    ayuGramSettingsActiveAccountId = accountId
    ayuGramSettingsStateValue = settings
    ayuGramSettingsStateLock.unlock()
    writeAyuBottomBarDefaults(settings)
}

/// Publish the root controller's own settings stream. Late callbacks from a
/// previous account are ignored; background account subscriptions never call it.
public func setAyuGramSettingsCurrent(_ settings: AyuGramSettings, accountId: AccountRecordId) -> Bool {
    precondition(Thread.isMainThread)
    ayuGramSettingsStateLock.lock()
    guard ayuGramSettingsActiveAccountId == accountId else {
        ayuGramSettingsStateLock.unlock()
        return false
    }
    ayuGramSettingsStateValue = settings
    ayuGramSettingsStateLock.unlock()
    writeAyuBottomBarDefaults(settings)
    return true
}

private func writeAyuBottomBarDefaults(_ settings: AyuGramSettings) {
    let settings = shadowDisguiseMasked(settings)
    let defaults = UserDefaults.standard
    defaults.set(settings.foldersAtBottom, forKey: AyuBottomBarDefaultsKeys.foldersAtBottom)
    defaults.set(settings.hideBottomSearch, forKey: AyuBottomBarDefaultsKeys.hideBottomSearch)
    defaults.set(settings.compactBottomBar, forKey: AyuBottomBarDefaultsKeys.compactBottomBar)
}

/// Restore the active root's tab-bar bridge before layout or on foreground.
/// This does not activate an old root that is still alive during account switching.
public func ayuSyncBottomBarDefaults(accountId: AccountRecordId) -> Bool {
    precondition(Thread.isMainThread)
    ayuGramSettingsStateLock.lock()
    guard ayuGramSettingsActiveAccountId == accountId else {
        ayuGramSettingsStateLock.unlock()
        return false
    }
    let settings = ayuGramSettingsStateValue
    ayuGramSettingsStateLock.unlock()
    writeAyuBottomBarDefaults(settings)
    return true
}

// Shared UserDefaults keys for the three "bottom interface" toggles. Duplicated
// (as string literals) in the low-level tab-bar modules that cannot import
// TelegramCore. Keep the raw string values in sync across all readers.
public enum AyuBottomBarDefaultsKeys {
    public static let foldersAtBottom = "shadow.foldersAtBottom"
    public static let hideBottomSearch = "shadow.hideBottomSearch"
    public static let compactBottomBar = "shadow.compactBottomBar"
}

// Synchronous read inside a Postbox transaction — used by the low-level
// interception points (presence, typing, delete handling). A read must have no
// side effects on another account's UI or UserDefaults mirrors.
public func currentAyuGramSettings(transaction: Transaction) -> AyuGramSettings {
    return shadowDisguiseMasked(storedAyuGramSettings(transaction: transaction))
}

// The stored value, ignoring the disguise. Only for read-modify-write, so the
// Full disguise never writes its stock values over the real settings.
private func storedAyuGramSettings(transaction: Transaction) -> AyuGramSettings {
    let settings: AyuGramSettings
    if let entry = transaction.getPreferencesEntry(key: PreferencesKeys.ayuGramSettings)?.get(AyuGramSettings.self) {
        settings = entry
    } else {
        settings = AyuGramSettings.defaultSettings
    }
    return settings
}

public func updateAyuGramSettings(transaction: Transaction, _ f: (AyuGramSettings) -> AyuGramSettings) {
    let current = storedAyuGramSettings(transaction: transaction)
    let updated = f(current)
    if updated != current {
        transaction.setPreferencesEntry(key: PreferencesKeys.ayuGramSettings, value: PreferencesEntry(updated))
    }
}

public func updateAyuGramSettings(postbox: Postbox, _ f: @escaping (AyuGramSettings) -> AyuGramSettings) -> Signal<Never, NoError> {
    return postbox.transaction { transaction -> Void in
        updateAyuGramSettings(transaction: transaction, f)
    }
    |> ignoreValues
}

// Shadow: settings sync between accounts (ShadowSettingsSync.swift). These
// read the STORED values, never the disguise mask, so the Full disguise can
// never copy its stock values into another account.
public func shadowStoredAyuGramSettings(postbox: Postbox) -> Signal<AyuGramSettings, NoError> {
    return postbox.preferencesView(keys: [PreferencesKeys.ayuGramSettings])
    |> map { view -> AyuGramSettings in
        return view.values[PreferencesKeys.ayuGramSettings]?.get(AyuGramSettings.self) ?? AyuGramSettings.defaultSettings
    }
    |> distinctUntilChanged
}

public func shadowStoredAyuGramSettingsOnce(postbox: Postbox) -> Signal<AyuGramSettings, NoError> {
    return postbox.transaction { transaction -> AyuGramSettings in
        return storedAyuGramSettings(transaction: transaction)
    }
}

// Writes `source` (stored values) into the target account, keeping that
// account's own runtime state (ShadowSettingsSync.applying).
public func shadowApplySyncedAyuGramSettings(_ source: AyuGramSettings, to postbox: Postbox) -> Signal<Never, NoError> {
    return updateAyuGramSettings(postbox: postbox, { current in
        return ShadowSettingsSync.applying(source, to: current)
    })
}

// Reactive stream — used by the UI (settings screen) and the presence wiring.
public func ayuGramSettings(postbox: Postbox) -> Signal<AyuGramSettings, NoError> {
    return combineLatest(postbox.preferencesView(keys: [PreferencesKeys.ayuGramSettings]), shadowDisguiseModeSignal())
    |> map { view, _ -> AyuGramSettings in
        return shadowDisguiseMasked(view.values[PreferencesKeys.ayuGramSettings]?.get(AyuGramSettings.self) ?? AyuGramSettings.defaultSettings)
    }
}

// MARK: - Shadow disguise (ShadowDisguise.swift)

private let shadowDisguiseModeValue = ValuePromise<ShadowDisguise.Mode>(ShadowDisguise.shared.mode, ignoreRepeated: true)

public func shadowDisguiseModeSignal() -> Signal<ShadowDisguise.Mode, NoError> {
    return shadowDisguiseModeValue.get()
}

func shadowDisguiseMasked(_ settings: AyuGramSettings) -> AyuGramSettings {
    return ShadowDisguise.shared.isFull ? AyuGramSettings.vanillaSettings : settings
}

/// Switches the disguise and refreshes every reader: settings streams, the
/// tab-bar bridge and the hidden-account list.
public func setShadowDisguiseMode(_ mode: ShadowDisguise.Mode) {
    precondition(Thread.isMainThread)
    ShadowDisguise.shared.setMode(mode)
    shadowDisguiseModeValue.set(mode)
    ShadowHiddenAccounts.refresh()
    // Chat lists, folder badges and chat covers listen to these.
    NotificationCenter.default.post(name: ShadowSpaceStore.didChangeNotification, object: ShadowSpaceStore.shared)
    NotificationCenter.default.post(name: ShadowChatLockStore.didChangeNotification, object: ShadowChatLockStore.shared)
    ayuGramSettingsStateLock.lock()
    let settings = ayuGramSettingsStateValue
    ayuGramSettingsStateLock.unlock()
    writeAyuBottomBarDefaults(settings)
}

// Started once per account. Keep its cache and disk mirror independent; the
// root controller separately projects its own ordered stream into the UI.
public func keepAyuGramSettingsUpdated(postbox: Postbox, accountId: AccountRecordId) -> Signal<Never, NoError> {
    ayuGramSettingsStateLock.lock()
    ayuGramSettingsMediaAccounts[postbox.mediaBox.basePath] = accountId
    let _ = cachedAyuGramSettings(accountId: accountId)
    ayuGramSettingsStateLock.unlock()

    // Stored values: the per-account cache and mirror are masked on read.
    return postbox.preferencesView(keys: [PreferencesKeys.ayuGramSettings])
    |> map { view -> AyuGramSettings in
        return view.values[PreferencesKeys.ayuGramSettings]?.get(AyuGramSettings.self) ?? AyuGramSettings.defaultSettings
    }
    |> distinctUntilChanged
    |> map { settings -> AyuGramSettings in
        ayuGramSettingsStateLock.lock()
        ayuGramSettingsAccountValues[accountId] = settings
        // Preserve legacy synchronous consumers in processes without a root UI
        // (e.g. extensions). Once a root has selected an account, background
        // subscriptions can no longer touch its projection, even temporarily.
        if ayuGramSettingsActiveAccountId == nil {
            ayuGramSettingsStateValue = settings
        }
        ayuGramSettingsStateLock.unlock()
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: ayuSettingsMirrorKey(accountId: accountId))
        }
        return settings
    }
    |> ignoreValues
}

// Shadow: compiled regex filters are reused while the filter list is unchanged,
// so the chat history does not recompile them for every message.
private let shadowMessageFilterMatcherLock = NSLock()
private var shadowMessageFilterMatcherCache: ([ShadowMessageFilter], ShadowMessageFilterMatcher)?

func shadowMessageFilterMatcher(for filters: [ShadowMessageFilter]) -> ShadowMessageFilterMatcher {
    shadowMessageFilterMatcherLock.lock()
    defer { shadowMessageFilterMatcherLock.unlock() }
    if let cache = shadowMessageFilterMatcherCache, cache.0 == filters {
        return cache.1
    }
    let matcher = ShadowMessageFilterMatcher(filters: filters)
    shadowMessageFilterMatcherCache = (filters, matcher)
    return matcher
}
