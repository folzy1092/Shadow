import Foundation
import SwiftSignalKit
import Postbox
internal import TelegramApi


public enum NotificationTokenType {
    case aps(encrypt: Bool)
    case voip
    /// Shadow: a web push subscription whose endpoint is the user's relay server,
    /// which forwards each push to APNs for `token` (see `ShadowWebPush`).
    case webPush(serverUrl: String, sandbox: Bool)
}

func _internal_unregisterNotificationToken(account: Account, token: Data, type: NotificationTokenType, otherAccountUserIds: [PeerId.Id]) -> Signal<Never, NoError> {
    let mappedType: Int32
    switch type {
        case .aps:
            mappedType = 1
        case .voip:
            mappedType = 9
        case let .webPush(serverUrl, sandbox):
            return masterNotificationsKey(account: account, ignoreDisabled: false)
            |> mapToSignal { masterKey -> Signal<Never, NoError> in
                let endpoint = ShadowWebPush.endpoint(serverUrl: serverUrl, apnsToken: token, sandbox: sandbox, keyId: masterKey.id)
                guard let subscription = ShadowWebPush.subscriptionToken(endpoint: endpoint, masterKeyData: masterKey.data) else {
                    return .complete()
                }
                return account.network.request(Api.functions.account.unregisterDevice(tokenType: ShadowWebPush.tokenType, token: subscription, otherUids: otherAccountUserIds.map({ $0._internalGetInt64Value() })))
                |> retryRequest
                |> ignoreValues
            }
    }
    return account.network.request(Api.functions.account.unregisterDevice(tokenType: mappedType, token: hexString(token), otherUids: otherAccountUserIds.map({ $0._internalGetInt64Value() })))
    |> retryRequest
    |> ignoreValues
}

func _internal_registerNotificationToken(account: Account, token: Data, type: NotificationTokenType, sandbox: Bool, otherAccountUserIds: [PeerId.Id], excludeMutedChats: Bool, retryAttempt: Int = 0) -> Signal<NotificationTokenRegistrationResult, NoError> {
    return masterNotificationsKey(account: account, ignoreDisabled: false)
    |> mapToSignal { masterKey -> Signal<NotificationTokenRegistrationResult, NoError> in
        let mappedType: Int32
        var keyData = Data()
        var tokenString = hexString(token)
        switch type {
            case let .aps(encrypt):
                mappedType = 1
                if encrypt {
                    keyData = masterKey.data
                }
            case .voip:
                mappedType = 9
                keyData = masterKey.data
            case let .webPush(serverUrl, sandbox):
                mappedType = ShadowWebPush.tokenType
                keyData = masterKey.data
                let endpoint = ShadowWebPush.endpoint(serverUrl: serverUrl, apnsToken: token, sandbox: sandbox, keyId: masterKey.id)
                guard let subscription = ShadowWebPush.subscriptionToken(endpoint: endpoint, masterKeyData: masterKey.data) else {
                    Logger.shared.log("ShadowPush", "token_type=10 skipped: web push keys unavailable")
                    let result = NotificationTokenRegistrationResult.rpcError(code: 0, description: "WEB_PUSH_KEYS_UNAVAILABLE")
                    ShadowPushDiagnostics.shared.registrationFinished(accountId: account.id.int64, tokenType: ShadowWebPush.tokenType, result: result)
                    return .single(result)
                }
                tokenString = subscription
        }
        var flags: Int32 = 0
        if excludeMutedChats {
            flags |= 1 << 0
        }
        ShadowPushDiagnostics.shared.registrationStarted(accountId: account.id.int64, tokenType: mappedType, sandbox: sandbox, encrypted: !keyData.isEmpty, otherAccountCount: otherAccountUserIds.count, noMuted: excludeMutedChats)
        return account.network.request(Api.functions.account.registerDevice(flags: flags, tokenType: mappedType, token: tokenString, appSandbox: sandbox ? .boolTrue : .boolFalse, secret: Buffer(data: keyData), otherUids: otherAccountUserIds.map({ $0._internalGetInt64Value() })))
        |> map { value -> NotificationTokenRegistrationResult in
            let accepted: Bool
            switch value {
            case .boolTrue: accepted = true
            case .boolFalse: accepted = false
            }
            let result = NotificationTokenRegistrationResult.acknowledged(accepted)
            ShadowPushDiagnostics.shared.registrationFinished(accountId: account.id.int64, tokenType: mappedType, result: result)
            Logger.shared.log("ShadowPush", "token_type=\(mappedType) \(result.diagnosticDescription)")
            return result
        }
        |> `catch` { error -> Signal<NotificationTokenRegistrationResult, NoError> in
            let result = NotificationTokenRegistrationResult.rpcError(code: error.errorCode, description: error.errorDescription)
            ShadowPushDiagnostics.shared.registrationFinished(accountId: account.id.int64, tokenType: mappedType, result: result)
            Logger.shared.log("ShadowPush", "token_type=\(mappedType) \(result.diagnosticDescription)")
            return .single(result)
        }
        |> mapToSignal { result -> Signal<NotificationTokenRegistrationResult, NoError> in
            guard let retryDelay = result.retryDelay(attempt: retryAttempt) else { return .single(result) }
            // Cancelling registration (new token or account logout) cancels retries.
            return Signal<NotificationTokenRegistrationResult, NoError>.complete()
            |> delay(retryDelay, queue: .concurrentDefaultQueue())
            |> then(_internal_registerNotificationToken(account: account, token: token, type: type, sandbox: sandbox, otherAccountUserIds: otherAccountUserIds, excludeMutedChats: excludeMutedChats, retryAttempt: retryAttempt + 1))
        }
    }
}
