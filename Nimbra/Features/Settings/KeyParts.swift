import Accessibility
import NimbraCore
import SwiftUI

// What the pages and sheets about keys and certificates are made of.

nonisolated extension OpenPgpKey {
    /// "Ed25519, created Dec 1, 2025", and when it expires.
    var details: String {
        let created = Self.day(createdMs)
        guard let expiresMs else { return String(localized: "\(algorithm), created \(created)") }
        return String(localized: "\(algorithm), created \(created), expires \(Self.day(expiresMs))")
    }

    static func day(_ ms: Int64) -> String {
        Date(milliseconds: ms).formatted(date: .abbreviated, time: .omitted)
    }
}

nonisolated extension OpenPgpKeyOrigin {
    var label: String {
        switch self {
        case .imported: String(localized: "Imported")
        case .autocrypt: String(localized: "From their mail")
        case .wkd: String(localized: "From their domain")
        case .keyserver: String(localized: "From keys.openpgp.org")
        case .attached: String(localized: "Attached to a message")
        case .manual: String(localized: "Added by you")
        }
    }
}

nonisolated extension OpenPgpKeyTrust {
    var label: String {
        switch self {
        case .unverified: String(localized: "Not verified")
        case .verified: String(localized: "Verified")
        case .changed: String(localized: "Changed")
        }
    }

    var tone: SealTone {
        switch self {
        case .unverified: .neutral
        case .verified: .verified
        case .changed: .warning
        }
    }
}

nonisolated extension SecurityScheme {
    /// The standards' own names, the same in every language.
    var name: String { self == .openPgp ? "OpenPGP" : "S/MIME" }
}

/// A fingerprint in its groups of four, five to a line, to compare one by one.
struct FingerprintText: View {
    let fingerprint: String
    var color = Color.textPrimary
    /// The kit sets them at 12/20: more room between lines than Mono's 16.
    @ScaledMetric private var room: CGFloat = 4

    var body: some View {
        Text(verbatim: lines)
            .nimbraText(.mono)
            .lineSpacing(room)
            .foregroundStyle(color)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var lines: String {
        let groups = OpenPgpKey.groups(fingerprint)
        let rows = stride(from: 0, to: groups.count, by: 5).map { start in
            groups[start..<min(start + 5, groups.count)].joined(separator: " ")
        }
        return rows.joined(separator: "\n")
    }
}

/// A key's fingerprint and, under it, what it is, at the top of a card.
struct FingerprintBlock: View {
    let fingerprint: String
    var details: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Fingerprint")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
            FingerprintText(fingerprint: fingerprint)
            if let details {
                Text(verbatim: details)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

/// A fact and its label, as `FactsBlock` lines them up.
struct Fact: Identifiable {
    let label: LocalizedStringKey
    let value: String
    let id: Int
}

/// Facts one under another, their labels in a column: a certificate's Subject, Issued by and
/// Valid until, or who signed a message.
struct FactsBlock: View {
    let facts: [Fact]
    @ScaledMetric private var labelWidth: CGFloat

    init(_ facts: [Fact], labelWidth: CGFloat) {
        self.facts = facts
        _labelWidth = ScaledMetric(wrappedValue: labelWidth, relativeTo: .footnote)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(facts) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(fact.label)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: labelWidth, alignment: .leading)
                    Text(verbatim: fact.value)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

extension SecurityCertificate {
    /// Whose it is: the name and its addresses, each once.
    var owner: String {
        var seen: Set<String> = []
        return ([name] + addresses).filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "\n")
    }

    /// What a certificate says of itself.
    var facts: [Fact] {
        [
            Fact(label: "Subject", value: owner, id: 0),
            Fact(label: "Issued by", value: issuer, id: 1),
            Fact(label: "Valid until", value: OpenPgpKey.day(expiresMs), id: 2),
        ]
    }
}

/// Why something was refused, under what it was about; read out as it comes.
struct RefusedText: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .nimbraText(.footnote)
            .foregroundStyle(Color.accentRose)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 6)
            .onChange(of: text, initial: true) { _, text in
                AccessibilityNotification.Announcement(text).post()
            }
    }
}

/// A passphrase or a password being typed: dots unless its eye is tapped. It is not a
/// password of the system's to keep or fill in.
struct SecretRow: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let submit: () -> Void
    /// May be left empty.
    var isOptional = false
    /// Takes the focus as it comes up.
    var focuses = false
    @State private var isShown = false
    @FocusState private var focus: SecretFocus?

    var body: some View {
        FieldRow(label, divider: false) {
            SecretField(
                label: label, text: $text, revealed: isShown, isPassword: false,
                focus: $focus, hidden: .hidden, shown: .shown, prompt: isOptional ? "Optional" : "Required"
            )
            .submitLabel(.done)
            .onSubmit {
                focus = nil
                submit()
            }
        } accessory: {
            Button { isShown.toggle() } label: {
                Icon(.eye)
                    .foregroundStyle(isShown ? Color.accent : Color.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(-12)
            .accessibilityLabel(isShown ? Text("Hide password") : Text("Show password"))
        }
        .onAppear { if focuses { focus = .hidden } }
    }
}

/// Remove, in rose, asked first, and what goes with it.
struct RemoveKeyGroup: View {
    let title: LocalizedStringKey
    let ask: Text
    let footnote: Text
    let remove: () async -> Void
    @State private var asks = false
    @State private var isRemoving = false

    var body: some View {
        GroupCard {
            Button { asks = true } label: {
                ListRow(Text(title), icon: .trash, titleColor: .accentRose, iconColor: .accentRose, divider: false)
            }
            .buttonStyle(.plain)
            .disabled(isRemoving)
        }
        .alert(ask, isPresented: $asks) {
            Button("Cancel", role: .cancel) {}
            Button(title, role: .destructive) {
                isRemoving = true
                Task {
                    await remove()
                    isRemoving = false
                }
            }
        } message: { footnote }
        GroupFootnote(footnote)
    }
}
