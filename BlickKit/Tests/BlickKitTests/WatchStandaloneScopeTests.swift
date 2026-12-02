// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Testing
@testable import BlickKit

struct WatchStandaloneScopeTests {
    @Test func canActOnlyOnOwnAccountItems() {
        #expect(WatchStandaloneScope.canAct(itemAccount: "a", watchAccount: "a"))
        #expect(WatchStandaloneScope.canAct(itemAccount: nil, watchAccount: "a"))
        #expect(!WatchStandaloneScope.canAct(itemAccount: "b", watchAccount: "a"))
        #expect(WatchStandaloneScope.canAct(itemAccount: "b", watchAccount: nil))
        #expect(WatchStandaloneScope.canAct(itemAccount: nil, watchAccount: nil))
    }
}
