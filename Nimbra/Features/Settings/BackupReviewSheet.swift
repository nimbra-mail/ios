import NimbraCore
import SwiftUI

/// Settings › Backup › Import: what importing the file picked does, before anything
/// changes, in the Mac's words: the accounts here whose setup it replaces, the ones it adds
/// signed out (to sign in to after), and the ones it cannot add. Replace imports it.
struct BackupReviewSheet: View {
    let pending: PendingBackupImport
    let replace: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var barHeight: CGFloat = 74
    @State private var textHeight: CGFloat = 240
    @State private var buttonHeight: CGFloat = 72

    var body: some View {
        VStack(spacing: 0) {
            NavTitle(title: Text("Replace your settings?"))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    GroupFootnote(summary)
                    if let templates = AppModel.addedTemplates(review) {
                        GroupFootnote(Text(verbatim: templates))
                    }
                    // MARK: Spaces: a file with two or more replaces this iPhone's.
                    if review.spaces > 0 {
                        GroupFootnote(Text("Its \(Int(review.spaces)) Spaces replace yours.", comment: "Settings › Backup › Import: the file brings its own Spaces (two or more)."))
                    }
                    // MARK: Filters: the file's join those here.
                    if review.filters > 0 {
                        GroupFootnote(filters)
                    }
                    addresses("ACCOUNTS ON THIS IPHONE", review.accounts, icon: .user)
                    if !review.added.isEmpty {
                        addresses("ADDED, SIGNED OUT", review.added, icon: .plus)
                        GroupFootnote(Text("It also adds \(AppModel.listed(review.added)), signed out: sign in once it is done."))
                    }
                    if !review.missing.isEmpty {
                        addresses("NOT ON THIS IPHONE", review.missing, icon: .alert)
                        GroupFootnote(review.missing.count == 1
                            ? Text("\(AppModel.listed(review.missing)) is not on this iPhone: add it, then import again to bring back its signatures.")
                            : Text("\(AppModel.listed(review.missing)) are not on this iPhone: add them, then import again to bring back their signatures."))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            PrimaryButton("Replace") {
                dismiss()
                replace()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonHeight = $0 }
        }
        // All of what it does in sight, before Replace.
        .presentationDetents([.height(barHeight + textHeight + buttonHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }

    private var review: BackupReview { pending.review }

    /// What it replaces, as the Mac's dialog says it.
    private var summary: Text {
        review.accounts.isEmpty
            ? Text("Your preferences become the ones in “\(pending.name)”.")
            : Text("Your preferences become the ones in “\(pending.name)”, and so do the signatures, addresses and label colors of \(AppModel.listed(review.accounts)).")
    }

    /// The filters it adds, and how many of them move mail to Trash, as the Mac's dialog says it.
    private var filters: Text {
        var said = String(localized: "It adds \(Int(review.filters)) filters to yours.", comment: "Settings › Backup › Import.")
        if review.trashFilters > 0 {
            said += " " + String(localized: "\(Int(review.trashFilters)) of them move mail to Trash.", comment: "Settings › Backup › Import: of the filters it adds.")
        }
        return Text(verbatim: said)
    }

    @ViewBuilder
    private func addresses(_ title: LocalizedStringKey, _ list: [String], icon: NimbraIcon) -> some View {
        if !list.isEmpty {
            SectionHeader(title)
            GroupCard {
                ForEach(Array(list.enumerated()), id: \.offset) { index, address in
                    ListRow(Text(verbatim: address), icon: icon, divider: index > 0)
                        .lineLimit(1)
                }
            }
        }
    }
}
