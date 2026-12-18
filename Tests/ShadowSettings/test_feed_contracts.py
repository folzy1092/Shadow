"""Source contracts for «Лента» (beta, 1.9.0)."""
from pathlib import Path
import re
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
SUB = ROOT / "submodules"


def read(path):
    return (SUB / path).read_text(encoding="utf-8")


class FeedContracts(unittest.TestCase):
    def test_settings(self):
        settings = read("TelegramCore/Sources/AyuGram/AyuGramSettings.swift")
        for line in ("public var feedEnabled: Bool = false", "public var feedAutoplay: Bool = true", "public var feedShowFolders: Bool = false",
                     "public var feedIncludeMuted: Bool = true", "public var feedIncludeArchived: Bool = false", "public var feedMarkRead: Bool = true",
                     "public var feedPosition: Int32 = 1", "settings.feedEnabled = false"):
            self.assertIn(line, settings)
        document = read("TelegramCore/Sources/AyuGram/ShadowSettingsDocument.swift")
        self.assertIn('key == "feedPosition" && (0...3).contains(number)', document)
        component = read("TelegramUI/Components/TabBarComponent/Sources/TabBarComponent.swift")
        self.assertIn("final class TabBarLeadingButtonView: UIView", component)
        self.assertIn("let leadingSize = CGSize(width: barHeight, height: barHeight)", component)
        node = read("../submodules/TabBarUI/Sources/TabBarContollerNode.swift".replace("../submodules/", ""))
        self.assertIn('static let leadingItemIdentifier = "shadow.tab.leading"', node)
        root = read("TelegramUI/Sources/TelegramRootController.swift")
        self.assertIn('place == .leading ? "shadow.tab.leading" : nil', root)

    def test_tab(self):
        root = read("TelegramUI/Sources/TelegramRootController.swift")
        self.assertIn("shadowInsertFeed(feedController, into: &controllers, position: feedSettings.feedPosition)", root)
        self.assertIn("private func shadowObserveFeedSettings()", root)
        self.assertIn("self.shadowObserveFeedSettings()", root)
        self.assertIn("controllers.firstIndex(where: { $0 === chatListController })", root)
        controller = read("TelegramUI/Sources/ShadowFeedController.swift")
        self.assertIn('self.tabBarItem.title = "Лента"', controller)
        self.assertIn("webView.loadFileURL(index, allowingReadAccessTo: self.folder)", controller)
        self.assertIn("ChatControllerImpl.openMessageReplies(", controller)
        self.assertIn("keepStack: .always", controller)

    def test_page_and_bridge_agree(self):
        page = read("TelegramCore/Sources/AyuGram/ShadowFeedPage.swift")
        controller = read("TelegramUI/Sources/ShadowFeedController.swift")
        sent = set(re.findall(r"post\(\{ action: '(\w+)'", page))
        handled = set(re.findall(r'case "(\w+)":', controller))
        self.assertTrue(sent)
        self.assertEqual(sent - handled, set())
        for call in ("Feed.init(", "Feed.setPosts(", "Feed.appendPosts(", "Feed.prependPosts(", "Feed.mediaReady(", "Feed.updateReactions(", "Feed.setChips(", "Feed.setConfig("):
            self.assertIn(call, controller)
            self.assertIn(call.split(".")[1].rstrip("("), page)
        # Instagram-like autoplay: a second in the middle of the screen, muted.
        self.assertIn("}, 1000);", page)
        self.assertIn("v.muted = false", page)

    def test_only_local_posts_without_ads(self):
        collect = read("TelegramCore/Sources/AyuGram/ShadowFeedCollect.swift")
        self.assertIn("shadowLocalHideReason(message, settings: settings, accountPeerId: accountPeerId) != nil", collect)
        self.assertNotIn("fetchMessageHistoryHole", collect)
        self.assertIn("ShadowChatLockStore.shared.requiresUnlock", collect)
        self.assertIn("applyMaxReadIndexInteractively(index:", collect)

    def test_album_expansion_preserves_local_filter(self):
        collect = read("TelegramCore/Sources/AyuGram/ShadowFeedCollect.swift")
        render_album = collect.split("public static func posts(", 1)[1].split("let textMessage", 1)[0]
        self.assertIn("shadowLocalHideReason(message, settings: settings, accountPeerId: accountPeerId) == nil", render_album)
        self.assertIn("messages.filter", render_album)
        self.assertIn("shadowLocalHideReason($0, settings: settings, accountPeerId: accountPeerId) == nil", render_album)

    def test_paging_and_refresh_use_stable_ids(self):
        controller = read("TelegramUI/Sources/ShadowFeedController.swift")
        self.assertIn("ShadowFeed.unpagedReferences(self.refs, pagedIds: self.pagedPostIds", controller)
        self.assertIn("self.pagedPostIds.subtract(removedIds)", controller)
        self.assertIn("ShadowFeed.newTopReferences(refs, newest: newest, knownIds: known", controller)
        self.assertIn("self.refs.sort(by: ShadowFeedCollect.Ref.newestFirst)", controller)
        page = read("TelegramCore/Sources/AyuGram/ShadowFeedPage.swift")
        self.assertIn("S.pendingNew = S.pendingNew.filter(keep)", page)
        self.assertIn("fresh.concat(S.posts).sort(newestFirst)", page)

    def test_reaction_refresh_respects_settings_and_the_visible_post(self):
        controller = read("TelegramUI/Sources/ShadowFeedController.swift")
        react = controller.split("    private func react(", 1)[1].split("    private func openURL(", 1)[0]
        self.assertIn("let settings = self.settings", react)
        self.assertIn("ShadowFeedCollect.posts(account: account, refs: [ref], settings: settings)", react)
        self.assertIn("self.settings == settings", react)
        self.assertIn("self.refsById[id]?.id == ref.id", react)
        self.assertIn("!ShadowChatLockStore.shared.requiresUnlock", react)
        self.assertIn("!ShadowSpaceStore.shared.isHidden", react)
        self.assertIn("self.chipPeerIds().contains(ref.id.peerId)", react)
        self.assertIn("let post = self.absorb(page, allowedIds: [id]).first", react)
        self.assertNotIn("let post = page.posts.first", react)

    @unittest.skipUnless(shutil.which("node"), "Node.js is unavailable")
    def test_actual_page_keeps_equal_second_order_and_drops_hidden_pending_posts(self):
        page = read("TelegramCore/Sources/AyuGram/ShadowFeedPage.swift")
        script = page.split("<script>", 1)[1].split("</script>", 1)[0]
        harness = r"""
const assert = require('node:assert/strict');
const script = require('node:fs').readFileSync(0, 'utf8');
const noop = () => {};
const pill = { style: {} };
const window = { scrollY: 0, addEventListener: noop };
const document = {
    addEventListener: noop,
    querySelector: () => ({ getBoundingClientRect: () => ({ bottom: 40 }) }),
    getElementById: id => id === 'newpill' ? pill : { addEventListener: noop }
};
const { state, feed, showPending } = new Function('window', 'document', 'setInterval',
    script + '\nrender = () => {}; return { state: S, feed: window.Feed, showPending: hideNewPill };')(window, document, noop);
const make = (timestamp, messageId, peer) => ({
    id: peer + ':0:' + messageId, timestamp, messageId, namespace: 0
});
const hidden = '9007199254740993', visible = '9007199254740992';
const before = make(33, 8, hidden), sameTime = make(33, 8, visible), after = make(32, 2, '8');
const sameTimeLower = make(33, 7, '5'), pending = make(34, 9, visible), pendingHidden = make(34, 9, hidden);
feed.setPosts([before, after], true);
feed.prependPosts([sameTimeLower, sameTime]);
assert.deepEqual(state.posts, [before, sameTime, sameTimeLower, after]);
window.scrollY = 160;
feed.prependPosts([pendingHidden, pending]);
assert.equal(state.pendingNew.length, 2);
feed.removeChannel(hidden, false);
assert.deepEqual(state.pendingNew, [pending]);
assert.equal(state.hasMore, false);
showPending();
assert.deepEqual(state.posts, [pending, sameTime, sameTimeLower, after]);
assert.equal(pill.style.display, 'none');
"""
        subprocess.run(["node", "-e", harness], input=script, text=True, check=True)

    def test_foundation_suite(self):
        script = (ROOT / "build-system/ci/test_shadow_foundation.py").read_text(encoding="utf-8")
        self.assertIn("Tests/ShadowSettings/FeedTests.swift", script)


if __name__ == "__main__":
    unittest.main()
