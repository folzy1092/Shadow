import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit
import EncryptionProvider

/// Typing activity and live typing drafts.
extension ReplayContext {
    func applyAddPeerInputActivity(_ chatPeerId: PeerActivitySpace, _ peerId: PeerId?, _ activity: PeerInputActivity?) {
        if let peerId = peerId {
            // Shadow: «В сети по активности» — typing, recording a voice or video message,
            // choosing a sticker… is activity too, like an incoming message
            // (updatePeerPresenceLastActivities in StateReplay+Finalize). The interpreter only
            // passes activities from a batch less than 60 s old.
            if activity != nil, peerId.namespace == Namespaces.Peer.CloudUser, peerId != accountPeerId, currentAyuGramSettings(transaction: transaction).activityOnline {
                recordPeerActivityTimestamp(peerId: peerId, timestamp: Int32(Date().timeIntervalSince1970), into: &peerActivityTimestamps)
            }
            if updatedTypingActivities[chatPeerId] == nil {
                updatedTypingActivities[chatPeerId] = [peerId: activity]
            } else {
                updatedTypingActivities[chatPeerId]![peerId] = activity
            }
        } else if chatPeerId.peerId.namespace == Namespaces.Peer.SecretChat {
            updatedSecretChatTypingActivities.insert(chatPeerId.peerId)
        }
    }
    
    func applyAddPeerLiveTypingDraftUpdate(_ peerAndThreadId: PeerAndThreadId, _ id: Int64, _ timestamp: Int32, _ authorId: PeerId, _ canStop: Bool, _ keepOnStop: Bool, _ content: PeerLiveTypingDraftUpdateContent) {
        if liveTypingDraftUpdates[peerAndThreadId] == nil {
            liveTypingDraftUpdates[peerAndThreadId] = []
        }
        liveTypingDraftUpdates[peerAndThreadId]?.append(.update(LiveTypingDraftUpdate.Update(
            id: id,
            threadId: peerAndThreadId.threadId,
            authorId: authorId,
            timestamp: timestamp,
            canStop: canStop,
            keepOnStop: keepOnStop,
            content: content
        )))
        if peerAndThreadId.threadId != nil {
            let allKey = PeerAndThreadId(peerId: peerAndThreadId.peerId, threadId: nil)
            if liveTypingDraftUpdates[allKey] == nil {
                liveTypingDraftUpdates[allKey] = []
            }
            liveTypingDraftUpdates[allKey]?.append(.update(LiveTypingDraftUpdate.Update(
                id: id,
                threadId: peerAndThreadId.threadId,
                authorId: authorId,
                timestamp: timestamp,
                canStop: canStop,
                keepOnStop: keepOnStop,
                content: content
            )))
        }
    }
    
    func applyAddPeerLiveTypingDraftStop(_ peerAndThreadId: PeerAndThreadId, _ randomId: Int64, _ timestamp: Int32) {
        if liveTypingDraftUpdates[peerAndThreadId] == nil {
            liveTypingDraftUpdates[peerAndThreadId] = []
        }
        liveTypingDraftUpdates[peerAndThreadId]?.append(.stop(randomId: randomId, timestamp: timestamp))
        if peerAndThreadId.threadId != nil {
            let allKey = PeerAndThreadId(peerId: peerAndThreadId.peerId, threadId: nil)
            if liveTypingDraftUpdates[allKey] == nil {
                liveTypingDraftUpdates[allKey] = []
            }
            liveTypingDraftUpdates[allKey]?.append(.stop(randomId: randomId, timestamp: timestamp))
        }
    }
}
