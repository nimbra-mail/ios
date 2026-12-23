import Foundation

/// The screens Settings pushes.
nonisolated enum SettingsRoute: Hashable {
    case account(Account.ID)
    /// A signature of the account, or a new one (`nil`).
    case signature(account: Account.ID, id: String?)
    /// The addresses the account sends from (Send as), and adding one.
    case addresses(Account.ID)
    case newAddress(Account.ID)
    /// One address the account sends from: how it is sent and its signature.
    case address(Account.ID, String)
    /// The addresses that get a copy of everything the account sends.
    case alwaysBcc(Account.ID)
    /// The folders the account uses for Archive, Trash, Spam, Sent and Drafts.
    case roleFolders(Account.ID)
    /// A Microsoft account's shared mailboxes.
    case sharedMailboxes(Account.ID)
    case notifications
    /// Settings › Spaces.
    case spaces
    case blockedSenders
    case appearance
    case profilePictures
    /// The senders and domains whose remote images always load.
    case imagesFrom
    case privacy
    case about

    #if DEBUG
    /// Debug builds open a screen of Settings at launch, for screenshots:
    /// `-Present settings -SettingsScreen account|personal|signed-out|signature|addresses|addresses-imap|address|new-address|always-bcc|mailbox-behaviors|notifications|appearance|profile-pictures|images-from|privacy|about`
    /// (`signed-out`: the account with its own servers, its password refused).
    static var atLaunch: [SettingsRoute] {
        let account = SampleData.work.id
        return switch UserDefaults.standard.string(forKey: "SettingsScreen") {
        case "account": [.account(account)]
        case "personal": [.account(SampleData.personal.id)]
        case "signed-out": [.account(SampleData.personal.id)]
        case "signature": [.account(account), .signature(account: account, id: "sample-signature-work")]
        case "addresses": [.account(account), .addresses(account)]
        case "addresses-imap": [.account(SampleData.personal.id), .addresses(SampleData.personal.id)]
        case "address": [.account(account), .addresses(account), .address(account, "luan@gjokaj.dev")]
        case "new-address": [.account(SampleData.personal.id), .addresses(SampleData.personal.id), .newAddress(SampleData.personal.id)]
        case "always-bcc": [.account(account), .alwaysBcc(account)]
        case "mailbox-behaviors": [.account(SampleData.personal.id), .roleFolders(SampleData.personal.id)]
        case "notifications": [.notifications]
        case "spaces": [.spaces]
        case "appearance": [.appearance]
        case "profile-pictures": [.appearance, .profilePictures]
        case "images-from": [.appearance, .imagesFrom]
        case "privacy": [.privacy]
        case "about": [.about]
        default: []
        }
    }
    #endif
}
