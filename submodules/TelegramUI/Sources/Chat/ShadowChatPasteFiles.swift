import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import PresentationDataUtils
import PremiumUI
import ChatTextInputPanelNode

// Shadow: a copied file (Word, PDF, zip…) pasted into the composer is sent as a document
// (`ChatTextInputPanelPasteData.files`, detected in `ShadowPastedFiles`). Upstream's paste only
// knows text and media, so such a paste did nothing. Sending goes the way 📎 → «Файл» does
// (`presentICloudFileGallery`): the same upload limits, reply, grouping and paid-message alert,
// after a confirmation, because a paste is easy to make by accident.
extension ChatControllerImpl {
    func shadowPastePastedFiles(_ files: [ChatPastedFile]) {
        guard !files.isEmpty else {
            return
        }
        let removeFiles = {
            for file in files {
                try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
            }
        }
        if let peer = self.presentationInterfaceState.renderedPeer?.peer {
            var bannedFiles = false
            switch EnginePeer(peer) {
            case let .channel(channel):
                bannedFiles = channel.hasBannedPermission(.banSendFiles) != nil
            case let .legacyGroup(group):
                bannedFiles = group.hasBannedPermission(.banSendFiles)
            default:
                break
            }
            if bannedFiles {
                removeFiles()
                self.present(textAlertController(context: self.context, title: nil, text: "В этом чате нельзя отправлять файлы.", actions: [TextAlertAction(type: .defaultAction, title: "ОК", action: {})]), in: .window(.root))
                return
            }
        }

        let title: String
        if files.count == 1 {
            title = "Отправить файл?"
        } else {
            title = "Отправить файлы (\(files.count))?"
        }
        let text = files.map { "«\($0.fileName)»" }.joined(separator: "\n")
        self.chatDisplayNode.dismissInput()
        self.present(textAlertController(context: self.context, title: title, text: text, actions: [
            TextAlertAction(type: .genericAction, title: "Отмена", action: {
                removeFiles()
            }),
            TextAlertAction(type: .defaultAction, title: "Отправить", action: { [weak self] in
                guard let self else {
                    removeFiles()
                    return
                }
                self.shadowSendPastedFiles(files, removeFiles: removeFiles)
            })
        ], actionLayout: .horizontal), in: .window(.root))
    }

    private func shadowSendPastedFiles(_ files: [ChatPastedFile], removeFiles: @escaping () -> Void) {
        let _ = (self.context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: self.context.account.peerId),
            TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: false),
            TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: true)
        )
        |> deliverOnMainQueue).startStandalone(next: { [weak self] result in
            guard let self else {
                removeFiles()
                return
            }
            let (accountPeer, limits, premiumLimits) = result
            let isPremium = accountPeer?.isPremium ?? false

            for file in files {
                if file.size > Int64(premiumLimits.maxUploadFileParts) * 512 * 1024 {
                    removeFiles()
                    let controller = PremiumLimitScreen(context: self.context, subject: .files, count: 4, action: {
                        return true
                    })
                    self.push(controller)
                    return
                } else if file.size > Int64(limits.maxUploadFileParts) * 512 * 1024 && !isPremium {
                    removeFiles()
                    let context = self.context
                    var replaceImpl: ((ViewController) -> Void)?
                    let controller = PremiumLimitScreen(context: context, subject: .files, count: 2, action: {
                        replaceImpl?(PremiumIntroScreen(context: context, source: .upload))
                        return true
                    })
                    replaceImpl = { [weak controller] c in
                        controller?.replace(with: c)
                    }
                    self.push(controller)
                    return
                }
            }

            let replyMessageSubject = self.presentationInterfaceState.interfaceState.replyMessageSubject
            var groupingKey: Int64? = files.count > 1 ? Int64.random(in: Int64.min ... Int64.max) : nil
            var messages: [EnqueueMessage] = []
            for file in files {
                let fileId = Int64.random(in: Int64.min ... Int64.max)
                let resource = LocalFileReferenceMediaResource(localFilePath: file.url.path, randomId: fileId, isUniquelyReferencedTemporaryFile: true, size: file.size)
                let media = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: file.mimeType, size: file.size, attributes: [.FileName(fileName: file.fileName)], alternativeRepresentations: [])
                messages.append(.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: media), threadId: self.chatLocation.threadId, replyToMessageId: replyMessageSubject?.subjectModel, replyToStoryId: nil, localGroupingKey: groupingKey, correlationId: nil, bubbleUpEmojiOrStickersets: []))
                if groupingKey != nil, messages.count % 10 == 0 {
                    groupingKey = Int64.random(in: Int64.min ... Int64.max)
                }
            }

            if self.presentationInterfaceState.interfaceState.editMessage != nil {
                // Like 📎 → «Файл» while editing: the file replaces the edited message's media.
                self.editMessageMediaWithMessages(Array(messages.prefix(1)))
                return
            }

            self.chatDisplayNode.setupSendActionOnViewUpdate({ [weak self] in
                guard let self else {
                    return
                }
                self.chatDisplayNode.collapseInput()
                self.updateChatPresentationInterfaceState(animated: true, interactive: false, {
                    $0.updatedInterfaceState { $0.withUpdatedReplyMessageSubject(nil).withUpdatedSendMessageEffect(nil).withUpdatedPostSuggestionState(nil) }
                })
            }, nil)
            self.presentPaidMessageAlertIfNeeded(count: Int32(messages.count), completion: { [weak self] postpone in
                self?.sendMessages(messages, postpone: postpone)
            })
        })
    }
}
