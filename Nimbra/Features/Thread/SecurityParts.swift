import NimbraCore
import SwiftUI

/// A message's seals, under its sender (23 · Thread · Seal): tapping one opens what it means
/// (`SecuritySheet`).
struct MessageSeals: View {
    let security: MessageSecurity
    let open: () -> Void

    var body: some View {
        FlowLayout {
            ForEach(security.seals, id: \.self) { seal in
                Button(action: open) { SealChip(text: seal.title, tone: seal.tone) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Security"))
            }
        }
    }
}

/// The key a message was signed with took the place of another for its sender: compared before
/// it is trusted.
struct ChangedKeyNotice: View {
    let address: String
    let compare: () -> Void

    var body: some View {
        WarningCard {
            HStack(alignment: .top, spacing: 10) {
                Icon(.shieldAlert).foregroundStyle(Color.accentAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This key changed")
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.textPrimary)
                    Text("The OpenPGP key for \(address) changed. Before you trust it, check with them that the new fingerprint is theirs.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            PillButton(title: Text("Compare fingerprint"), isAccent: true, action: compare)
        }
    }
}

/// An OpenPGP key that came with the message (Add key puts it in the key book, not verified),
/// or why the message could not be decrypted, in place of its body.
struct KeyNotice: View {
    let icon: NimbraIcon
    let text: Text
    let button: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Icon(icon).foregroundStyle(Color.accent)
                text
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            PillButton(title: Text(button), isAccent: true, action: action)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.surfaceHover, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.borderSubtle))
    }
}

/// Security (23 · Seal details): what a message's seal means, who signed it and with what: an
/// OpenPGP key's fingerprint, to compare in Settings, or a certificate's subject, issuer and
/// end.
struct SecuritySheet: View {
    let security: MessageSecurity
    /// Compare fingerprint: the signer's key, in Settings' Keys.
    let compare: (String) -> Void
    @Environment(AppModel.self) private var app
    @State private var barHeight: CGFloat = 74
    @State private var partsHeight: CGFloat = 320
    @State private var known: KnownOpenPgpKey?

    private var signer: SecurityCertificate? { security.signature?.signer }
    private var isOpenPGP: Bool { security.scheme == .openPgp }

    var body: some View {
        VStack(spacing: 0) {
            NavTitle(title: Text("Security"))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            ScrollView {
                VStack(spacing: 8) {
                    if let seal = security.seals.first { heading(seal) }
                    if isOpenPGP { openPGP } else { certificate }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { partsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .sheetFits(barHeight + partsHeight)
        .task {
            guard isOpenPGP, let signer else { return }
            known = await app.bookKey(signer.fingerprint)?.known
        }
    }

    private func heading(_ seal: Seal) -> some View {
        VStack(spacing: 8) {
            Icon(seal.tone.icon, size: 26)
                .foregroundStyle(seal.tone.color)
                .frame(width: 56, height: 56)
                .background(seal.tone.fill, in: .circle)
                .padding(.bottom, 2)
            Text(verbatim: seal.title)
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: seal.detail(security.scheme))
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
    }

    // MARK: OpenPGP

    @ViewBuilder
    private var openPGP: some View {
        if let signer {
            GroupCard {
                FactsBlock(openPGPFacts(signer), labelWidth: 80)
                Divider().overlay(Color.borderSubtle)
                FingerprintBlock(fingerprint: signer.fingerprint, details: known?.key.details)
            }
        }
        // Only a key Nimbra has can be compared there.
        if let known {
            GroupCard {
                Button { compare(known.key.fingerprint) } label: {
                    ListRow(Text("Compare fingerprint"), icon: .shieldCheck, divider: false) { ListRowChevron() }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func openPGPFacts(_ signer: SecurityCertificate) -> [Fact] {
        var facts = [Fact(label: "Signed by", value: signer.owner, id: 0)]
        if let known { facts.append(Fact(label: "Key", value: known.trust.label, id: 1)) }
        encryption.map { facts.append($0) }
        return facts
    }

    /// With a signature its seal is the one explained: the encryption is said among the facts.
    private var encryption: Fact? {
        guard security.encryption == .decrypted, signer != nil else { return nil }
        return Fact(label: "Encrypted", value: Seal.encrypted.detail(security.scheme), id: 3)
    }

    // MARK: S/MIME

    @ViewBuilder
    private var certificate: some View {
        if let signer {
            GroupCard {
                FactsBlock(signer.facts + [encryption].compactMap(\.self), labelWidth: 88)
                Divider().overlay(Color.borderSubtle)
                FingerprintBlock(fingerprint: signer.fingerprint)
            }
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        SecuritySheet(security: SampleSecurity.jonahs) { _ in }
    }
    .environment(AppModel.sample())
}
