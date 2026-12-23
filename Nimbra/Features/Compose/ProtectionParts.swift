import Accessibility
import NimbraCore
import SwiftUI

/// What a message can ask for (22 · Compose · Menu).
private enum Asked: Hashable, CaseIterable {
    case sign, encrypt, both, off

    init(_ protection: MessageProtection?) {
        self = switch (protection?.sign ?? false, protection?.encrypt ?? false) {
        case (true, true): .both
        case (true, false): .sign
        case (false, true): .encrypt
        case (false, false): .off
        }
    }

    var signs: Bool { self == .sign || self == .both }
    var encrypts: Bool { self == .encrypt || self == .both }

    var title: String {
        switch self {
        case .sign: String(localized: "Sign")
        case .encrypt: String(localized: "Encrypt")
        case .both: String(localized: "Sign and encrypt")
        case .off: String(localized: "Off")
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .sign: .shieldCheck
        case .encrypt: .lock
        case .both: .shield
        case .off: .lockOpen
        }
    }
}

extension Composer {
    /// Whether Compose shows Sign and Encrypt: the account has something to do them with, or
    /// the message asks for them.
    var showsProtection: Bool { protection != nil || security?.scheme != nil }
}

/// The seal at the end of From (22 · Compose · Menu): what the message asks for, and the menu
/// to change it: Sign, Encrypt, both or Off, and Attach my public key.
struct ProtectionMenu: View {
    let composer: Composer
    @Environment(AppModel.self) private var app

    var body: some View {
        let asked = Asked(composer.protection)
        Menu {
            choices
            if composer.security?.hasOpenpgpKey == true || composer.attachesKey { ownKey }
        } label: {
            SealChip(text: asked.title, tone: asked == .off ? .neutral : .accent, icon: asked == .off ? .lockOpen : .lock)
        }
        .buttonStyle(.plain)
        // Only once the account in From is read: its defaults come first.
        .disabled(composer.defaultsOf != composer.from || composer.isSending)
        .accessibilityLabel(Text("Security"))
        .accessibilityValue(Text(verbatim: asked.title))
    }

    private var choices: some View {
        Picker(selection: Binding {
            Asked(composer.protection)
        } set: { asked in
            app.setProtection(sign: asked.signs, encrypt: asked.encrypts, for: composer)
        }) {
            ForEach(Asked.allCases, id: \.self) { asked in
                Label { Text(verbatim: asked.title) } icon: { Icon(asked.icon) }
                    .tag(asked)
            }
        } label: {
            Text("Security")
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    @ViewBuilder
    private var ownKey: some View {
        Divider()
        Toggle(isOn: Binding {
            composer.attachesKey
        } set: { on in
            app.setAttachesKey(on, for: composer)
        }) {
            Label { Text("Attach my public key") } icon: { Icon(.key) }
        }
    }
}

/// Why the message was not sent as it asks, over Subject (22 · Compose · No key): Find key, for
/// OpenPGP keys that are missing, then keys.openpgp.org if their domains have none, and Send
/// unencrypted. Nothing here is done unless it is tapped.
struct ProtectionCard: View {
    let composer: Composer
    let block: ProtectionBlock
    @Environment(AppModel.self) private var app

    var body: some View {
        WarningCard {
            HStack(alignment: .top, spacing: 10) {
                if block.isLooking {
                    ProgressView().tint(Color.accentAmber).frame(width: 20, height: 20)
                } else {
                    Icon(.shieldAlert).foregroundStyle(Color.accentAmber)
                }
                Text(verbatim: words)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            FlowLayout(spacing: 8, lineSpacing: 0) {
                if block.canFind, block.step != .noneOnServer { lookButton }
                PillButton(title: block.isEncrypting ? Text("Send unencrypted") : Text("Send unsigned")) {
                    Task { await app.sendWithout(composer) }
                }
            }
            .disabled(block.isLooking || composer.isSending)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onChange(of: words, initial: true) { _, words in
            AccessibilityNotification.Announcement(words).post()
        }
    }

    /// Their own domains first; keys.openpgp.org only as its own button, which names it.
    private var lookButton: some View {
        let onServer = block.asksServer
        let title = onServer ? Text("Search keys.openpgp.org") : isOne ? Text("Find key") : Text("Find keys")
        return PillButton(title: title, isAccent: true) {
            Task { await app.findKeys(composer, onServer: onServer) }
        }
    }

    private var isOne: Bool { block.missing.count < 2 }

    private var words: String {
        let problem = MailError.protection(block.problem).message
        switch block.step {
        case .ask:
            return problem
        case .finding, .searching:
            return isOne ? String(localized: "Looking for the key…") : String(localized: "Looking for the keys…")
        case .noneOnDomain:
            let none = isOne
                ? String(localized: "Their own domain doesn’t publish a key. You can search keys.openpgp.org, which then learns whose key you looked for.")
                : String(localized: "Their own domains don’t publish keys. You can search keys.openpgp.org, which then learns whose keys you looked for.")
            return problem + "\n" + none
        case .noneOnServer:
            let none = isOne
                ? String(localized: "keys.openpgp.org has no key for them either. Ask them to send you their key, or turn off Encrypt.")
                : String(localized: "keys.openpgp.org has no keys for them either. Ask them to send you their keys, or turn off Encrypt.")
            return problem + "\n" + none
        case .failed(let why, _):
            return problem + "\n" + String(localized: "The search didn’t work: \(why)")
        }
    }
}
