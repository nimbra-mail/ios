import SwiftUI

/// The kit's Button (Kind=Secondary) with words alone, under or in place of a
/// `PrimaryButton`.
struct SecondaryButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        ProviderButton(title: title, action: action) { EmptyView() }
            .multilineTextAlignment(.center)
    }
}
