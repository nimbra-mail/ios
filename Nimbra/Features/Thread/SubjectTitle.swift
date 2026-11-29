import SwiftUI

/// An open thread's subject in Geist SemiBold, its lines balanced so a long one reads wide
/// rather than as a ragged block, as the Mac sets it.
struct SubjectTitle: View {
    let subject: String

    var body: some View {
        BalancedLines {
            Text(verbatim: subject)
                .nimbraText(.subject)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
