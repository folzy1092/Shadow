import Foundation

@main
struct DocumentTests {
    static func main() throws {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            precondition(condition(), name)
            count += 1
        }
        func expectFailure(_ name: String, _ action: () throws -> Void) {
            do { try action(); preconditionFailure(name) }
            catch { count += 1 }
        }
        func fixture(_ settings: String, version: Int = 1, format: String = "shadow-settings") -> Data {
            return Data("{\"format\":\"\(format)\",\"version\":\(version),\"exportedAt\":\"2026-09-03T12:00:00Z\",\"settings\":\(settings)}".utf8)
        }
        let document = try ShadowSettingsDocument(settings: [
            "ghostMode": .bool(true), "compactBottomBar": .bool(false),
            "editedIndicatorText": .text("✎"), "attachmentSizeLimit": .integer(12884901888)
        ], date: Date(timeIntervalSince1970: 0))
        let encoded = try document.encoded()
        let roundTrip = try ShadowSettingsDocument.decode(encoded)
        check(roundTrip == document, "Round trip must preserve all values")
        let object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        let settings = object["settings"] as! [String: Any]
        check(settings["ghostMode"] as? Bool == true, "JSON uses booleans, not Postbox's 0/1 encoding")
        check(object["format"] as? String == "shadow-settings", "Format marker")

        let ignored = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":true,\"futureOption\":{\"nested\":[1,2]},\"ghostLastSeenTimestamp\":5}"))
        check(ignored.settings.count == 1, "Unknown and state fields must be ignored")
        let full = try ShadowSettingsDocument.decode(fixture("{\"spoofProfilePhoneValue\":\"+7 000\",\"customBannerEnabled\":true,\"messageFilters\":\"[]\"}"))
        check(full.settings["spoofProfilePhoneValue"] == .text("+7 000") && full.settings["customBannerEnabled"] == .bool(true) && full.settings["messageFilters"] == .text("[]"), "Profile spoof, banner and lists are transferable")
        expectFailure("Lists must be JSON text") { _ = try ShadowSettingsDocument.decode(fixture("{\"messageFilters\":[1]}")) }
        let partial = try ShadowSettingsDocument.decode(fixture("{\"compactBottomBar\":true}"))
        check(partial.settings["ghostMode"] == nil, "Missing values must remain absent")
        let filterPlaceholder = try ShadowSettingsDocument.decode(fixture("{\"messageFilterShowPlaceholder\":false}"))
        check(filterPlaceholder.settings["messageFilterShowPlaceholder"] == .bool(false), "Filter placeholder toggle is transferable")
        expectFailure("Invalid format") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":true}", format: "other")) }
        expectFailure("Future version") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":true}", version: 2)) }
        expectFailure("Unsupported old version") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":true}", version: 0)) }
        expectFailure("Malformed JSON") { _ = try ShadowSettingsDocument.decode(Data("{".utf8)) }
        expectFailure("Invalid bool string") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":\"yes\"}")) }
        expectFailure("Numeric bool") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":1}")) }
        expectFailure("Null bool") { _ = try ShadowSettingsDocument.decode(fixture("{\"ghostMode\":null}")) }
        expectFailure("Negative cleanup interval") { _ = try ShadowSettingsDocument.decode(fixture("{\"mediaAutoCleanInterval\":-1}")) }
        expectFailure("Invalid cleanup interval") { _ = try ShadowSettingsDocument.decode(fixture("{\"mediaAutoCleanInterval\":42}")) }
        expectFailure("Edit history retention out of range") { _ = try ShadowSettingsDocument.decode(fixture("{\"editHistoryRetention\":10}")) }
        let retention = try ShadowSettingsDocument.decode(fixture("{\"editHistoryRetention\":9}"))
        check(retention.settings["editHistoryRetention"] == .integer(9), "Edit history retention is transferable")
        expectFailure("Integer overflow") { _ = try ShadowSettingsDocument.decode(fixture("{\"attachmentSizeLimit\":9223372036854775808}")) }
        expectFailure("Empty settings") { _ = try ShadowSettingsDocument.decode(fixture("{}")) }
        expectFailure("Only unknown fields") { _ = try ShadowSettingsDocument.decode(fixture("{\"token\":\"secret\"}")) }
        expectFailure("Large document") { _ = try ShadowSettingsDocument.decode(Data(repeating: 32, count: ShadowSettingsDocument.maximumBytes + 1)) }
        expectFailure("State fields cannot be exported") { _ = try ShadowSettingsDocument(settings: ["ghostLastSeenTimestamp": .integer(1)]) }
        expectFailure("Too long spoof value") { _ = try ShadowSettingsDocument(settings: ["spoofProfileIdValue": .text(String(repeating: "1", count: 65))]) }
        expectFailure("Wrong value type on export") { _ = try ShadowSettingsDocument(settings: ["ghostMode": .integer(1)]) }
        expectFailure("Overlong marker") { _ = try ShadowSettingsDocument(settings: ["editedIndicatorText": .text(String(repeating: "a", count: 65))]) }
        let marker = try ShadowSettingsDocument(settings: ["editedIndicatorText": .text(String(repeating: "a", count: 64))])
        check(marker.settings.count == 1, "64-character marker is accepted")
        let scroll = try ShadowSettingsDocument(settings: ["bottomBarScrollMode": .integer(2)])
        check(scroll.settings["bottomBarScrollMode"] == .integer(2), "Scroll mode is portable")
        let bothDirections = try ShadowSettingsDocument(settings: ["bottomBarScrollMode": .integer(3)])
        let restoredScroll = try ShadowSettingsDocument.decode(bothDirections.encoded())
        check(restoredScroll.settings["bottomBarScrollMode"] == .integer(3), "Bidirectional scroll mode is portable")
        expectFailure("Unsupported scroll mode") { _ = try ShadowSettingsDocument(settings: ["bottomBarScrollMode": .integer(4)]) }
        let voiceTime = try ShadowSettingsDocument(settings: ["voiceTimeFormat": .integer(5), "voiceTimeRoundVideos": .bool(false), "voiceTimeInPlayer": .bool(true)])
        let restoredVoiceTime = try ShadowSettingsDocument.decode(voiceTime.encoded())
        check(restoredVoiceTime.settings["voiceTimeFormat"] == .integer(5), "Voice time format is portable")
        check(restoredVoiceTime.settings["voiceTimeInPlayer"] == .bool(true), "Voice time in player is portable")
        expectFailure("Unsupported voice time format") { _ = try ShadowSettingsDocument(settings: ["voiceTimeFormat": .integer(6)]) }
        let replyTimecode = try ShadowSettingsDocument(settings: ["replyTimecode": .bool(true), "replyTimecodeMode": .integer(0)])
        let restoredReplyTimecode = try ShadowSettingsDocument.decode(replyTimecode.encoded())
        check(restoredReplyTimecode.settings["replyTimecode"] == .bool(true), "Reply timecode is portable")
        check(restoredReplyTimecode.settings["replyTimecodeMode"] == .integer(0), "Reply timecode mode is portable")
        let chatVoiceSpeed = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["chatVoiceSpeed": .bool(true)]).encoded())
        check(chatVoiceSpeed.settings["chatVoiceSpeed"] == .bool(true), "Chat voice speed is portable")
        let ads = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["adFilterChannels": .bool(false), "adFilterGroups": .bool(true), "adFilterForwarded": .bool(true), "adHideCompletely": .bool(false)]).encoded())
        check(ads.settings["adFilterChannels"] == .bool(false) && ads.settings["adFilterGroups"] == .bool(true), "Ad places are portable")
        check(ads.settings["adFilterForwarded"] == .bool(true) && ads.settings["adHideCompletely"] == .bool(false), "Ad hiding is portable")
        let streak = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["showChatStreak": .bool(false)]).encoded())
        check(streak.settings["showChatStreak"] == .bool(false), "Chat streak toggle is portable")
        let banners = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["chatBannersEnabled": .bool(true)]).encoded())
        check(banners.settings["chatBannersEnabled"] == .bool(true), "Chat banners toggle is portable")
        let businessBot = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["businessBotPinned": .bool(false), "businessBotPinnedLayout": .integer(2), "businessBotPinnedFirst": .bool(true), "businessBotPinnedCompact": .bool(true)]).encoded())
        check(businessBot.settings["businessBotPinned"] == .bool(false) && businessBot.settings["businessBotPinnedLayout"] == .integer(2), "Business bot pin settings are portable")
        check(businessBot.settings["businessBotPinnedFirst"] == .bool(true) && businessBot.settings["businessBotPinnedCompact"] == .bool(true), "Business bot pin order and compact bot are portable")
        expectFailure("Unsupported business bot pin layout") { _ = try ShadowSettingsDocument(settings: ["businessBotPinnedLayout": .integer(4)]) }
        let silent = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["silentSend": .bool(true), "silentSendMode": .integer(1), "silentSendFrom": .integer(1380), "silentSendTo": .integer(480)]).encoded())
        check(silent.settings["silentSend"] == .bool(true) && silent.settings["silentSendMode"] == .integer(1), "Silent send is portable")
        check(silent.settings["silentSendFrom"] == .integer(1380) && silent.settings["silentSendTo"] == .integer(480), "Silent send schedule is portable")
        let translation = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["localChatTranslation": .bool(false)]).encoded())
        check(translation.settings["localChatTranslation"] == .bool(false), "Local chat translation toggle is portable")
        let activityOnline = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["activityOnline": .bool(true)]).encoded())
        check(activityOnline.settings["activityOnline"] == .bool(true), "Activity online toggle is portable")
        expectFailure("Activity online duration out of range") { _ = try ShadowSettingsDocument.decode(fixture("{\"activityOnlineDuration\":4}")) }
        let activityDuration = try ShadowSettingsDocument.decode(fixture("{\"activityOnlineDuration\":3}"))
        check(activityDuration.settings["activityOnlineDuration"] == .integer(3), "Activity online duration is transferable")
        let imitation = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["paperclipMenu": .bool(false)]).encoded())
        check(imitation.settings["paperclipMenu"] == .bool(false), "Activity imitation toggle is portable")
        // 2.0.0: formatting panel and translation pairs.
        let toolbar = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["inputToolbar": .bool(false), "inputToolbarButtons": .text("b,i,tr"), "inputTranslateTemplates": .text("ru>en,ru>kk")]).encoded())
        check(toolbar.settings["inputToolbar"] == .bool(false) && toolbar.settings["inputToolbarButtons"] == .text("b,i,tr"), "Formatting panel is portable")
        check(toolbar.settings["inputTranslateTemplates"] == .text("ru>en,ru>kk"), "Translation pairs are portable")
        check((try? ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["inputToolbarButtons": .text(String(repeating: "b,", count: 150))]).encoded())) == nil, "Oversized button list refused")
        let favorites = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["unlimitedFavorites": .bool(false)]).encoded())
        check(favorites.settings["unlimitedFavorites"] == .bool(false), "Unlimited favourites toggle is portable")
        // 2.3.1: the gallery camera tile's 13.2 camera.
        let newCamera = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["cameraTileNewCamera": .bool(true), "cameraTileCompact": .bool(true)]).encoded())
        check(newCamera.settings["cameraTileNewCamera"] == .bool(true) && newCamera.settings["cameraTileCompact"] == .bool(true), "Camera tile toggles are portable")
        let uploadAccelerator = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["mediaUploadAccelerator": .bool(true)]).encoded())
        check(uploadAccelerator.settings["mediaUploadAccelerator"] == .bool(true), "Upload accelerator toggle is portable")
        let quality = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["mediaSendQuality": .integer(2)]).encoded())
        check(quality.settings["mediaSendQuality"] == .integer(2), "Media send quality is portable")
        expectFailure("Unsupported media send quality") { _ = try ShadowSettingsDocument(settings: ["mediaSendQuality": .integer(3)]) }
        let prankSend = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["paperclipPrankSeconds": .integer(5), "paperclipPrankSendSeconds": .integer(0)]).encoded())
        check(prankSend.settings["paperclipPrankSendSeconds"] == .integer(0), "Prank sending seconds are portable (0 skips the phase)")
        expectFailure("Prank sending seconds out of range") { _ = try ShadowSettingsDocument(settings: ["paperclipPrankSendSeconds": .integer(61)]) }
        expectFailure("Unsupported silent send minute") { _ = try ShadowSettingsDocument(settings: ["silentSendTo": .integer(1440)]) }
        let snow = try ShadowSettingsDocument.decode(ShadowSettingsDocument(settings: ["chatSnow": .bool(true), "chatSnowIntensity": .integer(2)]).encoded())
        check(snow.settings["chatSnow"] == .bool(true), "Snow setting is portable")
        check(snow.settings["chatSnowIntensity"] == .integer(2), "Snow intensity is portable")
        expectFailure("Unsupported snow intensity") { _ = try ShadowSettingsDocument(settings: ["chatSnowIntensity": .integer(3)]) }
        let legacy = try ShadowSettingsDocument.decode(fixture(#"{"feedEnabled":true,"feedPosition":2,"ghostMode":true}"#))
        check(legacy.settings == ["ghostMode": .bool(true)], "Retired feed keys are ignored without enabling snow")
        expectFailure("Unsupported reply timecode mode") { _ = try ShadowSettingsDocument(settings: ["replyTimecodeMode": .integer(2)]) }
        let ghostPolicy = try ShadowSettingsDocument(settings: ["ghostAccountMode": .integer(3)])
        let restoredGhostPolicy = try ShadowSettingsDocument.decode(ghostPolicy.encoded())
        check(restoredGhostPolicy.settings["ghostAccountMode"] == .integer(3), "Ghost account policy is portable")
        expectFailure("Unsupported ghost account policy") { _ = try ShadowSettingsDocument(settings: ["ghostAccountMode": .integer(4)]) }
        let iconColors = try ShadowSettingsDocument(settings: ["monochromeSettingsIcons": .bool(true), "settingsIconBackgroundColor": .integer(0x1C1C1E), "settingsIconGlyphColor": .integer(0xFFFFFF)])
        let restoredIconColors = try ShadowSettingsDocument.decode(iconColors.encoded())
        check(restoredIconColors.settings["settingsIconBackgroundColor"] == .integer(0x1C1C1E), "Settings icon colors are portable")
        expectFailure("Icon color outside RGB") { _ = try ShadowSettingsDocument(settings: ["settingsIconGlyphColor": .integer(0x1000000)]) }
        let bots = try ShadowSettingsDocument(settings: ["preferUsernameForBots": .bool(true)])
        let restoredBots = try ShadowSettingsDocument.decode(bots.encoded())
        check(restoredBots.settings["preferUsernameForBots"] == .bool(true), "Bot names preference is portable")

        let screenshotColor = Int64(Int32(bitPattern: 0xFF12AB34))
        let screenshotDocument = try ShadowSettingsDocument(settings: [
            "screenshotBackground": .integer(2),
            "screenshotCustomColorARGB": .integer(screenshotColor)
        ])
        let restoredScreenshotDocument = try ShadowSettingsDocument.decode(screenshotDocument.encoded())
        check(restoredScreenshotDocument.settings["screenshotBackground"] == .integer(2), "Screenshot custom-color mode is portable")
        check(restoredScreenshotDocument.settings["screenshotCustomColorARGB"] == .integer(screenshotColor), "Screenshot custom color ARGB is portable")

        let legacyBlackScreenshot = try ShadowSettingsDocument(settings: ["screenshotBackground": .integer(3)])
        check(legacyBlackScreenshot.settings["screenshotBackground"] == .integer(3), "Legacy screenshot black background remains importable")
        expectFailure("Screenshot ARGB above Int32") {
            _ = try ShadowSettingsDocument(settings: ["screenshotCustomColorARGB": .integer(Int64(Int32.max) + 1)])
        }
        expectFailure("Screenshot ARGB below Int32") {
            _ = try ShadowSettingsDocument(settings: ["screenshotCustomColorARGB": .integer(Int64(Int32.min) - 1)])
        }

        // A folder called Inbox elsewhere is not iOS's Documents/Inbox.
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let inbox = scratch.appendingPathComponent("Inbox", isDirectory: true)
        try manager.createDirectory(at: inbox, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: scratch) }
        let source = inbox.appendingPathComponent(ShadowSettingsFile.exportFileName)
        try encoded.write(to: source)
        guard let copy = ShadowSettingsFile.takeIncoming(source) else {
            preconditionFailure("A regular settings file must be staged")
        }
        check((try? Data(contentsOf: copy)) == encoded, "Staging preserves file contents")
        ShadowSettingsFile.discard(copy)
        check(!manager.fileExists(atPath: copy.deletingLastPathComponent().path), "Staging directory removed")
        ShadowSettingsFile.discard(source)
        check((try? Data(contentsOf: source)) == encoded, "The original is never discarded")
        let folder = scratch.appendingPathComponent("folder.shadow-settings", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        check(ShadowSettingsFile.takeIncoming(folder) == nil, "Directories cannot be imported as settings")
        check(manager.fileExists(atPath: folder.path), "Rejected folder preserved")
        let large = scratch.appendingPathComponent("large.shadow-settings")
        try Data(repeating: 32, count: ShadowSettingsDocument.maximumBytes + 1).write(to: large)
        check(ShadowSettingsFile.takeIncoming(large) == nil, "Oversized files are rejected before copying")
        check(manager.fileExists(atPath: large.path), "Rejected file preserved")

        print("Shadow settings document: \(count) checks passed")
    }
}
