import SwiftUI
import UIKit

extension View {
    /// The tab bar this page sits in shows its items' icons without their names (Figma:
    /// Duo/Tab Bar · Compact, on an iPhone Duo's Split View half). SwiftUI always titles a
    /// tab, so the names move from the items' titles to their VoiceOver labels.
    func tabBarIconsOnly(_ isOn: Bool) -> some View {
        background { TabBarTitles(iconsOnly: isOn).allowsHitTesting(false) }
    }
}

private struct TabBarTitles: UIViewControllerRepresentable {
    let iconsOnly: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.iconsOnly = iconsOnly
    }

    final class Controller: UIViewController {
        var iconsOnly = false {
            didSet { apply() }
        }
        /// Each item's name, while its title is taken away.
        private var names: [ObjectIdentifier: String] = [:]

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }

        private func apply() {
            guard let items = tabBarController?.tabBar.items else { return }
            for item in items {
                let key = ObjectIdentifier(item)
                if iconsOnly {
                    if let title = item.title, !title.isEmpty {
                        names[key] = title
                        item.accessibilityLabel = title
                        item.title = nil
                    }
                } else if let name = names.removeValue(forKey: key) {
                    item.title = name
                    item.accessibilityLabel = nil
                }
            }
        }
    }
}
