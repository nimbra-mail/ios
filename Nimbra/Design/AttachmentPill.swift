import SwiftUI

/// The kit's Attachment Pill: a thread's attached files, right after its subject. The
/// Pill's fill, border and radius with the paperclip, and no colour of its own (no dot, no
/// count). As tall as the subject's line, so a row with files is as tall as one without.
struct AttachmentPill: View {
    @ScaledMetric private var height: CGFloat = 20

    var body: some View {
        Icon(.clip, size: 12)
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, 6)
            .frame(height: height)
            .background(Color.surfaceHover, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.borderSubtle))
            // Half a point up, as on the Mac: Geist sits a little low in its line, so
            // centred on it the paperclip reads under the subject's capitals.
            .offset(y: -0.5)
            .fixedSize()
            .accessibilityElement()
            .accessibilityLabel(Text("Has attachments"))
    }
}

#Preview {
    HStack(spacing: 6) {
        Text(verbatim: "Q4 launch plan").nimbraText(.subheadMedium)
        AttachmentPill()
    }
    .padding()
}
