import NimbraCore
import SwiftUI

/// Settings › Keys (21 · Keys): people's OpenPGP keys, where each came from and whether it was
/// verified, and importing one.
struct KeysView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsScreen(title: Text("Keys")) {
            SectionHeader("PEOPLE’S OPENPGP KEYS")
            if let book = app.keyBook { list(book) }
            GroupFootnote("The keys Nimbra encrypts mail to people with, and checks their signatures with.")
            GroupCard {
                NavigationLink(value: SettingsRoute.importPublicKey) {
                    ListRow(Text("Import a public key"), icon: .upload, divider: false) { ListRowChevron() }
                }
                .buttonStyle(.plain)
            }
            GroupFootnote("Nimbra adds one when you import it, find it while writing, or add it from a message.")
        }
        .task { await app.loadKeyBook() }
    }

    private func list(_ book: [KnownOpenPgpKey]) -> some View {
        GroupCard {
            if book.isEmpty {
                ListRow(Text("No keys yet"), titleColor: .textTertiary, divider: false)
            }
            ForEach(Array(book.enumerated()), id: \.element.key.fingerprint) { index, known in
                NavigationLink(value: SettingsRoute.key(known.key.fingerprint)) {
                    PersonKeyRow(known: known, divider: index > 0)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A person's key: their picture, their name, where the key came from, and its trust.
private struct PersonKeyRow: View {
    let known: KnownOpenPgpKey
    let divider: Bool

    var body: some View {
        HStack(spacing: 12) {
            // Initials: a key says a name, which nothing vouches for.
            AvatarView(person: known.key.owner, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: known.key.ownerName)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: known.origin.label)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            SealChip(text: known.trust.label, tone: known.trust.tone)
            ListRowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension OpenPgpKey {
    /// Who it says it is for.
    var owner: Person { Person(name: ownerName, email: addresses.first ?? "") }
}

/// A person's key (21 · Key): its fingerprint to compare with them, its trust and where it came
/// from, Mark as verified and Remove key. One that took another's place shows both, to accept
/// the new one or keep the old (21 · Key · Changed).
struct KeyView: View {
    let fingerprint: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var book: BookKey?
    @State private var isLoaded = false
    @State private var isChanging = false

    var body: some View {
        SettingsScreen(title: title) {
            if let book {
                KeyProfile(key: book.known.key)
                if book.known.trust == .changed { changed(book) } else { key(book) }
            } else if isLoaded {
                // Taken out of the book since.
                RefusedText(text: String(localized: "This key is no longer in Nimbra."))
            }
        }
        .task { await load() }
    }

    private var title: Text {
        book.map { Text(verbatim: $0.known.key.ownerName) } ?? Text("Key")
    }

    @ViewBuilder
    private func key(_ book: BookKey) -> some View {
        let known = book.known
        GroupCard {
            FingerprintBlock(fingerprint: known.key.fingerprint, details: known.key.details)
            ListRow(Text("Trust"), icon: .shield) { ListRowValue(Text(verbatim: known.trust.label)) }
                .accessibilityElement(children: .combine)
            ListRow(Text("Added"), icon: .mail) { ListRowValue(Text(verbatim: known.origin.label)) }
                .accessibilityElement(children: .combine)
        }
        // The user's own is theirs already, and goes with the account's key.
        if !book.isOwn {
            if known.trust == .unverified { verify(known.key) }
            remove(known.key)
        }
    }

    @ViewBuilder
    private func verify(_ key: OpenPgpKey) -> some View {
        SectionHeader("VERIFY")
        GroupCard {
            Button(action: accept) {
                ListRow(Text("Mark as verified"), icon: .shieldCheck, titleColor: .accent, divider: false)
            }
            .buttonStyle(.plain)
            .disabled(isChanging)
        }
        GroupFootnote(Text("Compare this fingerprint with \(key.ownerName). Ask them to read theirs to you, in person or on a call. Mark it verified only if every group matches."))
    }

    private func remove(_ key: OpenPgpKey) -> some View {
        let address = key.addresses.first ?? key.ownerName
        return RemoveKeyGroup(
            title: "Remove key", ask: Text("Remove the key for \(address)?"),
            footnote: Text("Mail to \(address) can’t be encrypted until Nimbra has a key for them again.")
        ) {
            if await app.removeBookKey(fingerprint) { dismiss() }
        }
    }

    // MARK: Changed

    @ViewBuilder
    private func changed(_ book: BookKey) -> some View {
        ChangedKeyCard(book: book)
        PrimaryButton("Accept new key", action: accept)
            .disabled(isChanging)
        Button(action: keepOld) {
            Text("Keep old key")
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.surfaceRaised, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderStrong))
                .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(isChanging)
        GroupFootnote("If they didn’t make a new key, keep the old one: someone else may have sent this one.")
    }

    // MARK: Behaviour

    private func load() async {
        book = await app.bookKey(fingerprint)
        isLoaded = true
    }

    /// Mark as verified, or Accept new key.
    private func accept() {
        change {
            if await app.verifyKey(fingerprint) { await load() }
        }
    }

    private func keepOld() {
        change {
            if await app.removeBookKey(fingerprint) { dismiss() }
        }
    }

    private func change(_ work: @escaping () async -> Void) {
        guard !isChanging else { return }
        isChanging = true
        Task {
            await work()
            isChanging = false
        }
    }
}

private struct KeyProfile: View {
    let key: OpenPgpKey

    var body: some View {
        VStack(spacing: 4) {
            AvatarView(person: key.owner, size: 64)
                .padding(.bottom, 6)
            Text(verbatim: key.ownerName)
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            // Every address the key says it is for; a key can name any number, so a few.
            ForEach(Array(key.addresses.prefix(8).enumerated()), id: \.offset) { _, address in
                Text(verbatim: address)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }
}

/// This key changed: both fingerprints, the old over the new.
private struct ChangedKeyCard: View {
    let book: BookKey

    var body: some View {
        let address = book.known.key.addresses.first ?? book.known.key.ownerName
        WarningCard(spacing: 10, padding: 16) {
            HStack(spacing: 10) {
                Icon(.shieldAlert).foregroundStyle(Color.accentAmber)
                Text("This key changed")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Text("The OpenPGP key for \(address) changed. Before you trust it, check with them that the new fingerprint is theirs.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let before = book.before {
                fingerprint("Before", before.key.fingerprint, color: .textTertiary)
            }
            fingerprint("Now", book.known.key.fingerprint, color: .textPrimary)
        }
    }

    private func fingerprint(_ label: LocalizedStringKey, _ fingerprint: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
            FingerprintText(fingerprint: fingerprint, color: color)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { KeysView() }
        .environment(AppModel.sample())
}
