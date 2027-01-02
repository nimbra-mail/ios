import Foundation
import NimbraCore

/// The screens Settings pushes.
nonisolated enum SettingsRoute: Hashable {
    /// The accounts in their Spaces and their order, and one Space.
    case accounts
    case space(String)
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
    /// What the account signs and encrypts with, and its key's own page when it has both.
    case security(Account.ID)
    case accountKey(Account.ID)
    case backUpKey(Account.ID)
    case importKey(Account.ID)
    case importCertificate(Account.ID)
    /// People's OpenPGP keys, one of them by its fingerprint, and importing one.
    case keys
    case key(String)
    case importPublicKey
    case notifications
    /// How lists look and what swipes do; how mail is shown; writing it; what sorts it.
    case lists
    case reading
    case composing
    case sorting
    /// The accounts' filters, one of them or a new one (nil), and the mail a search catches.
    case filters
    case filter(Account.ID, MailFilter.ID?)
    case caughtMail(Account.ID, query: String, count: Int)
    case blockedSenders
    case appearance
    case profilePictures
    /// The senders and domains whose remote images always load.
    case imagesFrom
    /// The senders whose new mail gets a star.
    case starredSenders
    case privacy
    case about

    #if DEBUG
    /// Debug builds open a screen of Settings at launch, for screenshots:
    /// `-Present settings -SettingsScreen account|accounts|personal|signed-out|signature|addresses|addresses-imap|address|new-address|always-bcc|mailbox-behaviors|notifications|lists|reading|composing|sorting|filters|new-filter|appearance|profile-pictures|images-from|starred-senders|privacy|about`,
    /// and `security|security-none|security-key|back-up-key|import-key|import-certificate|keys|key|key-changed`
    /// (`signed-out`: the account with its own servers, its password refused).
    static var atLaunch: [SettingsRoute] {
        let account = SampleData.work.id
        return switch UserDefaults.standard.string(forKey: "SettingsScreen") {
        case "account": [.account(account)]
        case "accounts": [.accounts]
        case "personal": [.account(SampleData.personal.id)]
        case "signed-out": [.account(SampleData.personal.id)]
        case "signature": [.account(account), .signature(account: account, id: "sample-signature-work")]
        case "addresses": [.account(account), .addresses(account)]
        case "addresses-imap": [.account(SampleData.personal.id), .addresses(SampleData.personal.id)]
        case "address": [.account(account), .addresses(account), .address(account, "luan@gjokaj.dev")]
        case "new-address": [.account(SampleData.personal.id), .addresses(SampleData.personal.id), .newAddress(SampleData.personal.id)]
        case "always-bcc": [.account(account), .alwaysBcc(account)]
        case "mailbox-behaviors": [.account(SampleData.personal.id), .roleFolders(SampleData.personal.id)]
        case "security": [.account(account), .security(account)]
        case "security-none": [.account(SampleData.personal.id), .security(SampleData.personal.id)]
        case "security-key": [.account(account), .security(account), .accountKey(account)]
        case "back-up-key": [.account(account), .security(account), .accountKey(account), .backUpKey(account)]
        case "import-key": [.account(SampleData.personal.id), .security(SampleData.personal.id), .importKey(SampleData.personal.id)]
        case "import-certificate": [.account(SampleData.personal.id), .security(SampleData.personal.id), .importCertificate(SampleData.personal.id)]
        case "keys": [.privacy, .keys]
        case "key": [.privacy, .keys, .key(SampleSecurity.jonahKey)]
        case "key-changed": [.privacy, .keys, .key(SampleSecurity.anaNewKey)]
        case "notifications": [.notifications]
        case "lists": [.lists]
        case "reading": [.reading]
        case "composing": [.composing]
        case "sorting": [.sorting]
        case "filters": [.sorting, .filters]
        case "new-filter": [.sorting, .filters, .filter(account, nil)]
        case "appearance": [.appearance]
        case "profile-pictures": [.appearance, .profilePictures]
        case "images-from": [.reading, .imagesFrom]
        case "starred-senders": [.lists, .starredSenders]
        case "privacy": [.privacy]
        case "about": [.about]
        default: []
        }
    }
    #endif
}
