import Foundation
import MtProtoKit
import Postbox
import SwiftSignalKit
internal import TelegramApi

// Explicitly confirmed history reads, stored in the account's own Postbox. Do
// not mix them with interactive reads, which have different privacy rules.
private let shadowExplicitHistoryReadKey = ValueBoxKey("shadow.explicit-history-reads.v1")

private struct ShadowExplicitHistoryReadQueue: Codable {
    struct Item: Codable, Equatable {
        let peerId: Int64
        let maxId: Int32
        var refused: Bool
    }

    var items: [Item]

    mutating func enqueue(bounds: [PeerId: Int32]) {
        var merged: [Int64: Item] = [:]
        for item in self.items {
            merged[item.peerId] = item
        }
        for (peerId, maxId) in bounds {
            let key = peerId.toInt64()
            let previous = merged[key]
            if let previous, previous.maxId >= maxId && !previous.refused {
                continue
            }
            merged[key] = Item(peerId: key, maxId: maxId, refused: false)
        }
        self.items = merged.values.sorted { $0.peerId < $1.peerId }
    }

    mutating func finish(_ item: Item, accepted: Bool) {
        // A later explicit action can already have moved the boundary. An old
        // reply must not erase or fail that new request.
        guard let index = self.items.firstIndex(of: item) else {
            return
        }
        if accepted {
            self.items.remove(at: index)
        } else {
            // Terminal error: store it without pretending it was accepted or
            // retrying a definitively refused request in a loop.
            self.items[index].refused = true
        }
    }
}

private func shadowExplicitHistoryReadQueue(_ entry: PreferencesEntry?) -> ShadowExplicitHistoryReadQueue {
    return entry?.get(ShadowExplicitHistoryReadQueue.self) ?? ShadowExplicitHistoryReadQueue(items: [])
}

func enqueueShadowExplicitHistoryReads(transaction: Transaction) {
    var bounds: [PeerId: Int32] = [:]
    let groups: [PeerGroupId] = [.root, Namespaces.PeerGroup.archive]
    for group in groups {
        for peerId in transaction.chatListGetAllPeerIds(groupId: group) {
            guard peerId.namespace != Namespaces.Peer.SecretChat,
                  let peer = transaction.getPeer(peerId),
                  peerKeepsReadState(peer),
                  apiInputPeer(peer) != nil else {
                continue
            }
            // Capture only known cloud ids. Neither 0 ("all" in some RPCs)
            // nor the old server-maximum sentinel are a safe replay boundary.
            var maxId: Int32 = 0
            let messageNamespace = Namespaces.Message.Cloud
            if let topId = transaction.getTopPeerMessageIndex(peerId: peerId, namespace: messageNamespace)?.id.id,
               topId > 0, topId < Int32.max - 1 {
                maxId = topId
            }
            if let states = transaction.getPeerReadStates(peerId) {
                for (namespace, state) in states where namespace == messageNamespace {
                    if case let .idBased(maxIncomingReadId, _, maxKnownId, _, _) = state {
                        for id in [maxIncomingReadId, maxKnownId] where id > 0 && id < Int32.max - 1 {
                            maxId = max(maxId, id)
                        }
                    }
                }
            }
            if maxId > 0 {
                bounds[peerId] = max(bounds[peerId] ?? 0, maxId)
            }
        }
    }
    guard !bounds.isEmpty else {
        return
    }

    transaction.updatePreferencesEntry(key: shadowExplicitHistoryReadKey, { entry in
        var queue = shadowExplicitHistoryReadQueue(entry)
        queue.enqueue(bounds: bounds)
        return PreferencesEntry(queue)
    })
    for group in groups {
        _internal_markAllChatsAsReadLocally(transaction: transaction, groupId: group, filterPredicate: nil, cloudReadLimits: bounds)
    }
}

func shadowRequestExplicitPeerHistoryRead(
    network: Network,
    stateManager: AccountStateManager,
    inputPeer: Api.InputPeer,
    maxId: Int32
) -> Signal<Bool, MTRpcError> {
    switch inputPeer {
    case let .inputPeerChannel(data):
        return network.request(Api.functions.channels.readHistory(
            channel: .inputChannel(.init(channelId: data.channelId, accessHash: data.accessHash)),
            maxId: maxId
        ))
        |> map { response in
            if case .boolTrue = response { return true }
            return false
        }
    default:
        return network.request(Api.functions.messages.readHistory(peer: inputPeer, maxId: maxId))
        |> map { result -> Bool in
            if case let .affectedMessages(data) = result {
                stateManager.addUpdateGroups([.updatePts(pts: data.pts, ptsCount: data.ptsCount)])
            }
            return true
        }
    }
}

private func sendShadowExplicitHistoryRead(
    postbox: Postbox,
    network: Network,
    stateManager: AccountStateManager,
    item: ShadowExplicitHistoryReadQueue.Item
) -> Signal<Never, NoError> {
    let peerId = PeerId(item.peerId)
    return postbox.transaction { transaction -> Api.InputPeer? in
        guard peerId.namespace != Namespaces.Peer.SecretChat,
              item.maxId > 0, item.maxId < Int32.max - 1,
              let peer = transaction.getPeer(peerId), peerKeepsReadState(peer) else {
            return nil
        }
        return apiInputPeer(peer)
    }
    |> mapToSignal { inputPeer -> Signal<Bool, NoError> in
        guard let inputPeer else {
            return .single(false)
        }
        return readStateRequestRetryingTransientErrors(
            shadowRequestExplicitPeerHistoryRead(network: network, stateManager: stateManager, inputPeer: inputPeer, maxId: item.maxId),
            describe: { "explicit history read through \(item.maxId)" }
        )
        |> map { $0 == true }
    }
    |> mapToSignal { accepted -> Signal<Never, NoError> in
        return postbox.transaction { transaction -> Void in
            transaction.updatePreferencesEntry(key: shadowExplicitHistoryReadKey, { entry in
                var queue = shadowExplicitHistoryReadQueue(entry)
                queue.finish(item, accepted: accepted)
                return queue.items.isEmpty ? nil : PreferencesEntry(queue)
            })
        }
        |> ignoreValues
    }
}

private final class ManagedShadowExplicitHistoryReads {
    private final class Push {
        let item: ShadowExplicitHistoryReadQueue.Item
        let disposable = MetaDisposable()

        init(item: ShadowExplicitHistoryReadQueue.Item) {
            self.item = item
        }

        deinit {
            self.disposable.dispose()
        }
    }

    private let postbox: Postbox
    private let network: Network
    private let stateManager: AccountStateManager
    private var pushes: [Int64: Push] = [:]

    init(postbox: Postbox, network: Network, stateManager: AccountStateManager) {
        self.postbox = postbox
        self.network = network
        self.stateManager = stateManager
    }

    func update(items: [ShadowExplicitHistoryReadQueue.Item]) {
        let available = items.filter { !$0.refused }
        let current = Dictionary(available.map { ($0.peerId, $0) }, uniquingKeysWith: { first, _ in first })
        for key in Array(self.pushes.keys) {
            if let push = self.pushes[key], current[key] != push.item {
                self.pushes.removeValue(forKey: key)
            }
        }
        for item in available {
            // Keep the existing bound on concurrent Telegram requests.
            if self.pushes.count >= 16 { break }
            guard self.pushes[item.peerId] == nil else { continue }
            let push = Push(item: item)
            self.pushes[item.peerId] = push
            push.disposable.set(sendShadowExplicitHistoryRead(
                postbox: self.postbox,
                network: self.network,
                stateManager: self.stateManager,
                item: item
            ).start())
        }
    }
}

func managedShadowExplicitHistoryReads(postbox: Postbox, network: Network, stateManager: AccountStateManager) -> Signal<Never, NoError> {
    return Signal { _ in
        let queue = Queue()
        let context = QueueLocalObject(queue: queue, generate: {
            return ManagedShadowExplicitHistoryReads(postbox: postbox, network: network, stateManager: stateManager)
        })
        return (postbox.preferencesView(keys: [shadowExplicitHistoryReadKey])
        |> map { shadowExplicitHistoryReadQueue($0.values[shadowExplicitHistoryReadKey]).items }
        |> distinctUntilChanged
        |> deliverOn(queue)).start(next: { items in
            context.with { context in
                context.update(items: items)
            }
        })
    }
}
