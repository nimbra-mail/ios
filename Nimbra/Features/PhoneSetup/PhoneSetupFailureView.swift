import SwiftUI

/// Why the settings did not come, in the middle, and the ways out at the bottom.
struct PhoneSetupFailureView: View {
    let failure: PhoneSetupFlow.Failure
    let close: () -> Void
    let scanAgain: () -> Void
    let useFile: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Scan", leading: .close, action: close)
            GeometryReader { proxy in
                ScrollView {
                    words
                        .frame(maxWidth: 440)
                        .padding(.horizontal, 32)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 12) {
                if failure == .camera {
                    PrimaryButton("Open Settings", action: openSettings)
                } else {
                    PrimaryButton("Scan again", action: scanAgain)
                }
                if failure == .camera || failure == .notFound {
                    SecondaryButton("Use a file", action: useFile)
                }
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
    }

    private var words: some View {
        VStack(spacing: 8) {
            Icon(failure == .notFound ? .wifiOff : failure == .camera ? .scan : .smartphone, size: 36)
                .foregroundStyle(Color.textTertiary)
                .padding(.bottom, 10)
            switch failure {
            case .camera: title("Nimbra is not allowed to use the camera. You can allow it in Settings.")
            case .notFound:
                title("Computer not found")
                detail("Put both devices on the same Wi-Fi, then scan again.")
            case .interrupted:
                title("The settings didn’t come through")
                detail("Show a new code on your computer, then scan again.")
            case .newer: title("Update Nimbra on this phone, then scan again.")
            }
        }
        .multilineTextAlignment(.center)
    }

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .nimbraText(.headline)
            .foregroundStyle(Color.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func detail(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .nimbraText(.subhead)
            .foregroundStyle(Color.textSecondary)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
