import NimbraCore
import SwiftUI

/// Settings › Backup › Import, and Scan a code: what importing the file picked (or what the
/// computer sent) does, before anything
/// changes, in the Mac's words: the accounts here whose setup it replaces, the ones it adds
/// signed out (to sign in to after), and the ones it cannot add. Replace imports it.
struct BackupReviewSheet: View {
    let pending: PendingBackupImport
    let replace: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Replace your settings?", leading: .close) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    GroupFootnote(summary)
                    // MARK: Spaces: a file with two or more replaces this iPhone's.
                    if review.spaces > 0 {
                        GroupFootnote(Text("Its \(Int(review.spaces)) Spaces replace yours.", comment: "Settings › Backup › Import: the file brings its own Spaces (two or more)."))
                    }
                    addresses("ACCOUNTS ON THIS IPHONE", review.accounts, icon: .user)
                    if !review.added.isEmpty {
                        addresses("ADDED, SIGNED OUT", review.added, icon: .plus)
                        GroupFootnote(Text("It also adds \(AppModel.listed(review.added)), signed out: sign in once it is done."))
                    }
                    if !review.missing.isEmpty {
                        addresses("NOT ON THIS IPHONE", review.missing, icon: .alert)
                        GroupFootnote(Text(verbatim: AppModel.missingSentence(review.missing)))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            PrimaryButton("Replace") {
                dismiss()
                replace()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }

    private var review: BackupReview { pending.review }

    /// What it replaces, as the Mac's dialog says it.
    private var summary: Text {
        guard let name = pending.name else {
            return review.accounts.isEmpty
                ? Text("Your preferences become the ones on your computer.")
                : Text("Your preferences become the ones on your computer, and so do the signatures, addresses and label colors of \(AppModel.listed(review.accounts)).")
        }
        return review.accounts.isEmpty
            ? Text("Your preferences become the ones in “\(name)”.")
            : Text("Your preferences become the ones in “\(name)”, and so do the signatures, addresses and label colors of \(AppModel.listed(review.accounts)).")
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
