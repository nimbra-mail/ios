import SwiftUI

/// "Draft" beside the sender of a message written but not sent yet, whoever wrote it.
struct DraftChip: View {
    var body: some View {
        Text("Draft")
            .nimbraText(.caption)
            .foregroundStyle(Color.accent)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.surfaceSelected, in: .capsule)
            .fixedSize()
    }
}
