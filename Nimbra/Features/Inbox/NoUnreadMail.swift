import SwiftUI

/// A list showing only unread mail, all of it read: says so, and offers the next box.
struct NoUnreadMail: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("No unread mail")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
            NextCategoryButton()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }
}
