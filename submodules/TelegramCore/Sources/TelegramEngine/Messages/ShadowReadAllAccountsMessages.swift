import MtProtoKit
import Postbox
import SwiftSignalKit
internal import TelegramApi

private func shadowCanReadOrdinaryDialog(accountPeerId: Int64, peerId: PeerId) -> Bool {
    return ShadowReadAllAccountsPolicy.canReadDialog(
        isOrdinary: peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel,
        isLocked: ShadowChatLockStore.shared.isLocked(accountPeerId: accountPeerId, peerId: peerId.toInt64()),
        isHidden: ShadowSpaceStore.shared.isHidden(accountPeerId: accountPeerId, peerId: peerId.toInt64())
    )
}

public extension TelegramEngine.Messages {
    /// Read-only consent snapshot. No "maximum server ID" sentinel is sent.
    func shadowVisibleReadBoundaries() -> Signal<[MessageId], NoError> {
        let accountPeerId = self.account.peerId.toInt64()
        return self.account.postbox.transaction { transaction -> [MessageId] in
            let peers = Set(transaction.chatListGetAllPeerIds(groupId: .root) + transaction.chatListGetAllPeerIds(groupId: Namespaces.PeerGroup.archive))
            var result: [MessageId] = []
            for peerId in peers.sorted() {
                guard shadowCanReadOrdinaryDialog(accountPeerId: accountPeerId, peerId: peerId),
                      let peer = transaction.getPeer(peerId), peerKeepsReadState(peer), apiInputPeer(peer) != nil else { continue }
                var known: [Int32] = []
                if let topId = transaction.getTopPeerMessageIndex(peerId: peerId, namespace: Namespaces.Message.Cloud)?.id.id {
                    known.append(topId)
                }
                for (namespace, state) in transaction.getPeerReadStates(peerId) ?? [] where namespace == Namespaces.Message.Cloud {
                    if case let .idBased(maxIncomingReadId, _, maxKnownId, _, _) = state {
                        known.append(contentsOf: [maxIncomingReadId, maxKnownId])
                    }
                }
                if let maxId = ShadowReadAllAccountsPolicy.highestKnownBoundary(known) {
                    result.append(MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: maxId))
                }
            }
            return result
        }
    }

    /// Sends only the snapshotted boundaries. This never updates unrelated
    /// unread state, settings, server mentions or the selected account.
    func shadowReadVisibleChatsExplicitly(boundaries: [MessageId], stillAllowed: @escaping () -> Bool) -> Signal<ShadowReadAllAccountsPolicy.Counts, NoError> {
        let account = self.account
        let accountPeerId = account.peerId.toInt64()
        var results: Signal<ShadowReadAllAccountsPolicy.Counts, NoError> = .single(.init())
        let batchSize = 8
        for start in stride(from: 0, to: boundaries.count, by: batchSize) {
            let batch = Array(boundaries[start ..< min(start + batchSize, boundaries.count)])
            results = results
            |> mapToSignal { totals -> Signal<ShadowReadAllAccountsPolicy.Counts, NoError> in
                guard stillAllowed() else { return .single(totals + .stopped) }
                return combineLatest(batch.map { boundary -> Signal<ShadowReadAllAccountsPolicy.Outcome, NoError> in
                    let peerId = boundary.peerId
                    let canRead: () -> Bool = {
                        return stillAllowed() && shadowCanReadOrdinaryDialog(accountPeerId: accountPeerId, peerId: peerId)
                    }
                    guard boundary.namespace == Namespaces.Message.Cloud,
                          ShadowReadAllAccountsPolicy.highestKnownBoundary([boundary.id]) != nil else { return .single(.excluded) }
                    return account.postbox.transaction { transaction -> Api.InputPeer? in
                        guard canRead(), let peer = transaction.getPeer(peerId), peerKeepsReadState(peer) else { return nil }
                        return apiInputPeer(peer)
                    }
                    |> mapToSignal { inputPeer -> Signal<ShadowReadAllAccountsPolicy.Outcome, NoError> in
                        guard stillAllowed() else { return .single(.stopped) }
                        guard canRead() else { return .single(.excluded) }
                        guard let inputPeer else { return .single(.failed) }
                        // Same ordinary readHistory RPCs as the single-account action.
                        let accepted: Signal<Bool, NoError>
                        switch inputPeer {
                        case let .inputPeerChannel(data):
                            accepted = account.network.request(Api.functions.channels.readHistory(
                                channel: .inputChannel(.init(channelId: data.channelId, accessHash: data.accessHash)),
                                maxId: boundary.id
                            ))
                            |> map { response -> Bool in
                                if case .boolTrue = response { return true }
                                return false
                            }
                            |> `catch` { _ in .single(false) }
                        default:
                            accepted = account.network.request(Api.functions.messages.readHistory(peer: inputPeer, maxId: boundary.id))
                            |> map { response -> Bool in
                                if case let .affectedMessages(data) = response {
                                    account.stateManager.addUpdateGroups([.updatePts(pts: data.pts, ptsCount: data.ptsCount)])
                                }
                                return true
                            }
                            |> `catch` { _ in .single(false) }
                        }
                        return accepted
                        |> mapToSignal { success -> Signal<ShadowReadAllAccountsPolicy.Outcome, NoError> in
                            guard success else { return .single(.failed) }
                            return account.postbox.transaction { transaction -> ShadowReadAllAccountsPolicy.Outcome in
                                if canRead() { transaction.applyIncomingReadMaxId(boundary) }
                                return .succeeded
                            }
                        }
                    }
                    |> timeout(12.0, queue: .mainQueue(), alternate: .single(.timedOut))
                })
                |> map { totals + ShadowReadAllAccountsPolicy.Counts(outcomes: $0) }
            }
        }
        return results
    }
}
