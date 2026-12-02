// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

public enum WatchItemRoute: Equatable, Sendable {
    case byOwner
    case account(String)
    case drop

    public static func decide(itemAccount: String?, listed: [String], open: Set<String>) -> WatchItemRoute {
        guard let itemAccount else { return .byOwner }
        return listed.contains(itemAccount) && open.contains(itemAccount) ? .account(itemAccount) : .drop
    }
}
