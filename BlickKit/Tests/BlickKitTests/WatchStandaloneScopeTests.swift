// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Testing
@testable import BlickKit

struct WatchStandaloneScopeTests {
    @Test func canActOnlyOnOwnAccountItems() {
        #expect(WatchStandaloneScope.canAct(itemAccount: "a", watchAccount: "a", severalAccounts: true))
        #expect(WatchStandaloneScope.canAct(itemAccount: nil, watchAccount: "a", severalAccounts: true))
        #expect(!WatchStandaloneScope.canAct(itemAccount: "b", watchAccount: "a", severalAccounts: true))
    }

    @Test func watchWithoutAnAccountActsOnlyWithOneAccount() {
        #expect(WatchStandaloneScope.canAct(itemAccount: "b", watchAccount: nil, severalAccounts: false))
        #expect(WatchStandaloneScope.canAct(itemAccount: nil, watchAccount: nil, severalAccounts: false))
        #expect(!WatchStandaloneScope.canAct(itemAccount: "b", watchAccount: nil, severalAccounts: true))
        #expect(!WatchStandaloneScope.canAct(itemAccount: nil, watchAccount: nil, severalAccounts: true))
    }
}
