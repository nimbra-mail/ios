import NimbraCore
import SwiftUI

/// The colours an account or a label can be given, as the Mac's swatches: none first (a
/// dashed ring), then the engine's palette, each a dot in a round target; the one picked
/// has a ring around it. Wraps to the width it has.
struct ColorSwatches: View {
    let palette: [PaletteColor]
    /// The colour picked (`#rrggbb`), nil for none.
    let selection: String?
    let pick: (String?) -> Void

    @ScaledMetric(relativeTo: .body) private var target: CGFloat = 40

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: target), spacing: 4)], alignment: .leading, spacing: 4) {
            swatch(nil, name: Text("None"))
            ForEach(palette, id: \.hex) { color in
                swatch(color.hex, name: color.label)
            }
        }
    }

    private func swatch(_ hex: String?, name: Text) -> some View {
        let isPicked = selection?.lowercased() == hex
        return Button { pick(hex) } label: {
            ZStack {
                if let color = Color(engineHex: hex) {
                    Circle().fill(color).padding(target * 0.15)
                } else {
                    Circle()
                        .strokeBorder(Color.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .padding(target * 0.15)
                }
                if isPicked {
                    Circle().strokeBorder(Color.textPrimary, lineWidth: 2).padding(target * 0.04)
                }
            }
            .frame(width: target, height: target)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

extension PaletteColor {
    /// Its name, for VoiceOver: the engine's English name, in the app's language.
    var label: Text {
        switch name {
        case "Red": Text("Red")
        case "Orange": Text("Orange")
        case "Yellow": Text("Yellow")
        case "Green": Text("Green")
        case "Mint": Text("Mint")
        case "Teal": Text("Teal")
        case "Blue": Text("Blue")
        case "Purple": Text("Purple")
        case "Pink": Text("Pink")
        case "Gray": Text("Gray")
        default: Text(verbatim: name)
        }
    }
}
