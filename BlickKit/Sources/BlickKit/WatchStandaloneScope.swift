// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Foundation

public enum WatchStandaloneScope {
    public static func canAct(itemAccount: String?, watchAccount: String?) -> Bool {
        guard let itemAccount, let watchAccount else { return true }
        return itemAccount == watchAccount
    }
}
