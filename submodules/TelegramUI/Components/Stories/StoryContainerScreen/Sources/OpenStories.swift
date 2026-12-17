import Foundation
import UIKit
import Display
import AccountContext
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AvatarNode

public extension StoryContainerScreen {
    static func openArchivedStories(context: AccountContext, parentController: ViewController, avatarNode: AvatarNode, sharedProgressDisposable: MetaDisposable?) {
        let storyContent = StoryContentContextImpl(context: context, isHidden: true, focusedPeerId: nil, singlePeer: false)
        let signal = storyContent.state
        |> take(1)
        |> mapToSignal { state -> Signal<Void, NoError> in
            if let slice = state.slice {
                return waitUntilStoryMediaPreloaded(context: context, peerId: slice.effectivePeer.id, storyItem: slice.item.storyItem)
                |> timeout(4.0, queue: .mainQueue(), alternate: .complete())
                |> map { _ -> Void in
                }
                |> then(.single(Void()))
            } else {
                return .single(Void())
            }
        }
        |> deliverOnMainQueue
        |> map { [weak parentController, weak avatarNode] _ -> Void in
            var transitionIn: StoryContainerScreen.TransitionIn?
            if let avatarNode {
                transitionIn = StoryContainerScreen.TransitionIn(
                    sourceView: avatarNode.view,
                    sourceRect: avatarNode.view.bounds,
                    sourceCornerRadius: avatarNode.view.bounds.width * 0.5,
                    sourceIsAvatar: false
                )
                avatarNode.isHidden = true
            }
            
            let storyContainerScreen = StoryContainerScreen(
                context: context,
                content: storyContent,
                transitionIn: transitionIn,
                transitionOut: { peerId, _ in
                    if let avatarNode {
                        let destinationView = avatarNode.view
                        return StoryContainerScreen.TransitionOut(
                            destinationView: destinationView,
                            transitionView: StoryContainerScreen.TransitionView(
                                makeView: { [weak destinationView] in
                                    let parentView = UIView()
                                    if let copyView = destinationView?.snapshotContentTree(unhide: true) {
                                        parentView.addSubview(copyView)
                                    }
                                    return parentView
                                },
                                updateView: { copyView, state, transition in
                                    guard let view = copyView.subviews.first else {
                                        return
                                    }
                                    let size = state.sourceSize.interpolate(to: state.destinationSize, amount: state.progress)
                                    transition.setPosition(view: view, position: CGPoint(x: size.width * 0.5, y: size.height * 0.5))
                                    transition.setScale(view: view, scale: size.width / state.destinationSize.width)
                                },
                                insertCloneTransitionView: nil
                            ),
                            destinationRect: destinationView.bounds,
                            destinationCornerRadius: destinationView.bounds.width * 0.5,
                            destinationIsAvatar: false,
                            completed: { [weak avatarNode] in
                                guard let avatarNode else {
                                    return
                                }
                                avatarNode.isHidden = false
                            }
                        )
                    } else {
                        return nil
                    }
                }
            )
            parentController?.push(storyContainerScreen)
        }
        |> ignoreValues
        
        let disposable = avatarNode.pushLoadingStatus(signal: signal)
        if let sharedProgressDisposable {
            sharedProgressDisposable.set(disposable)
        }
    }
    
    static func openPeerStories(context: AccountContext, peerId: EnginePeer.Id, parentController: ViewController, avatarNode: AvatarNode?, sharedProgressDisposable: MetaDisposable? = nil) {
        return openPeerStoriesCustom(
            context: context,
            peerId: peerId,
            isHidden: false,
            singlePeer: true,
            parentController: parentController,
            transitionIn: { [weak avatarNode] in
                if let avatarNode {
                    let transitionIn = StoryContainerScreen.TransitionIn(
                        sourceView: avatarNode.view,
                        sourceRect: avatarNode.view.bounds,
                        sourceCornerRadius: avatarNode.view.bounds.width * 0.5,
                        sourceIsAvatar: false
                    )
                    avatarNode.isHidden = true
                    return transitionIn
                } else {
                    return nil
                }
            },
            transitionOut: { [weak avatarNode] _ in
                if let avatarNode {
                    let destinationView = avatarNode.view
                    return StoryContainerScreen.TransitionOut(
                        destinationView: destinationView,
                        transitionView: StoryContainerScreen.TransitionView(
                            makeView: { [weak destinationView] in
                                let parentView = UIView()
                                if let copyView = destinationView?.snapshotContentTree(unhide: true) {
                                    parentView.addSubview(copyView)
                                }
                                return parentView
                            },
                            updateView: { copyView, state, transition in
                                guard let view = copyView.subviews.first else {
                                    return
                                }
                                let size = state.sourceSize.interpolate(to: state.destinationSize, amount: state.progress)
                                transition.setPosition(view: view, position: CGPoint(x: size.width * 0.5, y: size.height * 0.5))
                                transition.setScale(view: view, scale: size.width / state.destinationSize.width)
                            },
                            insertCloneTransitionView: nil
                        ),
                        destinationRect: destinationView.bounds,
                        destinationCornerRadius: destinationView.bounds.width * 0.5,
                        destinationIsAvatar: false,
                        completed: { [weak avatarNode] in
                            guard let avatarNode else {
                                return
                            }
                            avatarNode.isHidden = false
                        }
                    )
                } else {
                    return nil
                }
            },
            setFocusedItem: { _ in
            },
            setProgress: { [weak avatarNode] signal in
                guard let avatarNode else {
                    return
                }
                let disposable = avatarNode.pushLoadingStatus(signal: signal)
                if let sharedProgressDisposable {
                    sharedProgressDisposable.set(disposable)
                }
            }
        )
    }
    
    private enum ShadowStoryWarning: Equatable {
        case offerGhost
        case hideView
    }

    private static func shadowStoryWarning(context: AccountContext, peerId: EnginePeer.Id) -> ShadowStoryWarning? {
        guard peerId != context.account.peerId else {
            return nil
        }
        // The account opening the story may differ from the current root UI during a switch.
        let ayuSettings = currentAyuGramSettings(accountId: context.account.id)
        if ayuSettings.offerGhostBeforeStories, !ayuSettings.ghostMode {
            return .offerGhost
        }
        if ayuSettings.effectiveAskBeforeStoryView, !ayuSettings.effectiveHideStoryViews {
            return .hideView
        }
        return nil
    }

    /// The direct-link route keeps its existing viewing behavior. This adds only a
    /// confirmation, not a settings write or a temporary Ghost Mode session.
    static func presentShadowStoryLinkWarningIfNeeded(
        context: AccountContext,
        peerId: EnginePeer.Id,
        presentationData: PresentationData,
        present: (ViewController) -> Void,
        onConfirm: @escaping () -> Void
    ) -> Bool {
        guard shadowStoryWarning(context: context, peerId: peerId) != nil else {
            return false
        }

        var confirmed = false
        let alert = standardTextAlertController(
            theme: AlertControllerTheme(presentationData: presentationData),
            title: nil,
            text: "Открыть историю с этого аккаунта?",
            actions: [
                TextAlertAction(type: .defaultAction, title: "Смотреть", action: {
                    guard !confirmed else {
                        return
                    }
                    confirmed = true
                    onConfirm()
                }),
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
            ]
        )
        present(alert)
        return true
    }

    static func openPeerStoriesCustom(
        context: AccountContext,
        peerId: EnginePeer.Id,
        focusOnId: Int32? = nil,
        isHidden: Bool,
        initialOrder: [EnginePeer.Id] = [],
        singlePeer: Bool,
        parentController: ViewController,
        transitionIn: @escaping () -> StoryContainerScreen.TransitionIn?,
        transitionOut: @escaping (EnginePeer.Id) -> StoryContainerScreen.TransitionOut?,
        setFocusedItem: @escaping (Signal<EngineStoryId?, NoError>) -> Void,
        setProgress: @escaping (Signal<Never, NoError>) -> Void,
        completion: @escaping (StoryContainerScreen) -> Void = { _ in }
    ) {
        let warning = shadowStoryWarning(context: context, peerId: peerId)
        if warning == .offerGhost {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let proceed = { [weak parentController] (ghostSession: ShadowStoryGhostSession?) in
                guard let parentController else {
                    ghostSession?.end()
                    return
                }
                openPeerStoriesCustomProceed(
                    context: context,
                    peerId: peerId,
                    focusOnId: focusOnId,
                    isHidden: isHidden,
                    initialOrder: initialOrder,
                    singlePeer: singlePeer,
                    parentController: parentController,
                    transitionIn: transitionIn,
                    transitionOut: transitionOut,
                    setFocusedItem: setFocusedItem,
                    setProgress: setProgress,
                    completion: completion,
                    ghostSession: ghostSession
                )
            }
            // Shadow: «Включить призрака» turns Ghost Mode on only until the
            // stories are closed (ShadowStoryGhostSession), then it goes back.
            let alertController = standardTextAlertController(
                theme: AlertControllerTheme(presentationData: presentationData),
                title: "Режим призрака выключен",
                text: "Автор увидит, что вы смотрели историю. Включить призрака, пока смотрите?",
                actions: [
                    TextAlertAction(type: .defaultAction, title: "Включить призрака", action: {
                        ShadowStoryGhostSession.begin(context: context, completion: { session in
                            proceed(session)
                        })
                    }),
                    TextAlertAction(type: .genericAction, title: "Смотреть так", action: {
                        proceed(nil)
                    }),
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
                ],
                actionLayout: .vertical
            )
            parentController.present(alertController, in: .window(.root))
            return
        }
        if warning == .hideView {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let proceed = { [weak parentController] in
                guard let parentController else {
                    return
                }
                openPeerStoriesCustomProceed(
                    context: context,
                    peerId: peerId,
                    focusOnId: focusOnId,
                    isHidden: isHidden,
                    initialOrder: initialOrder,
                    singlePeer: singlePeer,
                    parentController: parentController,
                    transitionIn: transitionIn,
                    transitionOut: transitionOut,
                    setFocusedItem: setFocusedItem,
                    setProgress: setProgress,
                    completion: completion,
                    ghostSession: nil
                )
            }
            let alertController = standardTextAlertController(
                theme: AlertControllerTheme(presentationData: presentationData),
                title: nil,
                text: "Вы собираетесь просмотреть историю.\n\nСкрыть просмотр истории?",
                actions: [
                    TextAlertAction(type: .genericAction, title: "Смотреть так", action: {
                        proceed()
                    }),
                    TextAlertAction(type: .defaultAction, title: "Да, скрыть", action: {
                        let _ = updateAyuGramSettings(postbox: context.account.postbox, { settings in
                            var settings = settings
                            settings.hideStoryViews = true
                            return settings
                        }).start(completed: {
                            proceed()
                        })
                    }),
                    TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
                ],
                actionLayout: .vertical
            )
            parentController.present(alertController, in: .window(.root))
            return
        }

        openPeerStoriesCustomProceed(
            context: context,
            peerId: peerId,
            focusOnId: focusOnId,
            isHidden: isHidden,
            initialOrder: initialOrder,
            singlePeer: singlePeer,
            parentController: parentController,
            transitionIn: transitionIn,
            transitionOut: transitionOut,
            setFocusedItem: setFocusedItem,
            setProgress: setProgress,
            completion: completion,
            ghostSession: nil
        )
    }

    private static func openPeerStoriesCustomProceed(
        context: AccountContext,
        peerId: EnginePeer.Id,
        focusOnId: Int32?,
        isHidden: Bool,
        initialOrder: [EnginePeer.Id],
        singlePeer: Bool,
        parentController: ViewController,
        transitionIn: @escaping () -> StoryContainerScreen.TransitionIn?,
        transitionOut: @escaping (EnginePeer.Id) -> StoryContainerScreen.TransitionOut?,
        setFocusedItem: @escaping (Signal<EngineStoryId?, NoError>) -> Void,
        setProgress: @escaping (Signal<Never, NoError>) -> Void,
        completion: @escaping (StoryContainerScreen) -> Void,
        ghostSession: ShadowStoryGhostSession?
    ) {
        // Shadow: the temporary ghost ends with the screen; if the screen never
        // appears (nothing to show, loading cancelled), it ends right away.
        var didHandOverGhostSession = false
        let storyContent = StoryContentContextImpl(context: context, isHidden: isHidden, focusedPeerId: peerId, focusedStoryId: focusOnId, singlePeer: singlePeer, fixedOrder: initialOrder)
        let signal = storyContent.state
        |> take(1)
        |> mapToSignal { state -> Signal<StoryContentContextState, NoError> in
            if let slice = state.slice {
                #if DEBUG && false
                if "".isEmpty {
                    return .single(state)
                    |> delay(4.0, queue: .mainQueue())
                }
                #endif
                
                return waitUntilStoryMediaPreloaded(context: context, peerId: slice.effectivePeer.id, storyItem: slice.item.storyItem)
                |> timeout(4.0, queue: .mainQueue(), alternate: .complete())
                |> map { _ -> StoryContentContextState in
                }
                |> then(.single(state))
            } else {
                return .single(state)
            }
        }
        |> deliverOnMainQueue
        |> map { [weak parentController] state -> Void in
            if state.slice == nil {
                return
            }
            guard let parentController else {
                return
            }
            
            let transitionIn: StoryContainerScreen.TransitionIn? = transitionIn()
            
            let storyContainerScreen = StoryContainerScreen(
                context: context,
                content: storyContent,
                transitionIn: transitionIn,
                transitionOut: { peerId, _ in
                    return transitionOut(peerId)
                }
            )
            if let ghostSession {
                storyContainerScreen.shadowGhostSession = ghostSession
                didHandOverGhostSession = true
            }
            setFocusedItem(storyContainerScreen.focusedItem)
            parentController.push(storyContainerScreen)
            completion(storyContainerScreen)
        }
        |> ignoreValues
        |> afterDisposed {
            Queue.mainQueue().async {
                if !didHandOverGhostSession {
                    ghostSession?.end()
                }
            }
        }
        
        setProgress(signal)
    }
}
