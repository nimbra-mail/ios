import SwiftUI

/// A shortened link's exact address, selectable and scrollable before leaving the app.
struct FullLinkSheet: View {
    let url: URL
    let open: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var barHeight: CGFloat = 74
    @State private var linkHeight: CGFloat = 140
    @State private var buttonsHeight: CGFloat = 130

    var body: some View {
        VStack(spacing: 0) {
            NavTitle(title: Text("Full Link"))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: url.shownHost)
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                        .textSelection(.enabled)
                    Text(verbatim: url.absoluteString)
                        .nimbraText(.mono)
                        .foregroundStyle(Color.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color.surfaceHover, in: .rect(cornerRadius: 14))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { linkHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 10) {
                ProviderButton(title: "Copy Link", action: { UIPasteboard.general.url = url }) { EmptyView() }
                PrimaryButton("Open Link") {
                    dismiss()
                    open()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
        }
        .sheetFits(barHeight + linkHeight + buttonsHeight)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }
}
