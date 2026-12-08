import SwiftUI
import UIKit

extension View {
    /// Applies the theme picked in Settings (`Appearance`) and its colours
    /// (`ThemeColors`, a trait) to every window, sheets included. Set on the window, as `preferredColorScheme` only reaches the nearest
    /// presentation and does not go back to the system's reliably.
    func appliesAppearance() -> some View {
        modifier(AppearanceModifier())
    }
}

private struct AppearanceModifier: ViewModifier {
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(ThemeColors.key) private var colors = ThemeColors.nimbra

    func body(content: Content) -> some View {
        content
            .environment(\.themeColors, colors)
            .onChange(of: appearance, initial: true) {
                forEachWindow { $0.overrideUserInterfaceStyle = appearance.style }
            }
            .onChange(of: colors, initial: true) {
                forEachWindow { $0.traitOverrides.themeColors = colors }
            }
            #if DEBUG
            // Screenshots of a change while shown: `-ThemeColorsLater nimbra,nord` opens in
            // the first and switches to the second 4 s in.
            .task {
                guard let switches = UserDefaults.standard.string(forKey: "ThemeColorsLater") else { return }
                let themes = switches.split(separator: ",").compactMap { ThemeColors(rawValue: String($0)) }
                guard themes.count == 2 else { return }
                colors = themes[0]
                try? await Task.sleep(for: .seconds(4))
                colors = themes[1]
            }
            #endif
    }

    private func forEachWindow(_ body: (UIWindow) -> Void) {
        for scene in UIApplication.shared.connectedScenes {
            guard let scene = scene as? UIWindowScene else { continue }
            scene.windows.forEach(body)
        }
    }
}
