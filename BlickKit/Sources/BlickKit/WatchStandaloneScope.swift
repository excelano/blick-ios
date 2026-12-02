// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum WatchStandaloneScope {
    public static func canAct(itemAccount: String?, watchAccount: String?, severalAccounts: Bool) -> Bool {
        guard let watchAccount else { return !severalAccounts }
        guard let itemAccount else { return true }
        return itemAccount == watchAccount
    }
}
