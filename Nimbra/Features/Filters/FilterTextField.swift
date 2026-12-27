import SwiftUI

/// The field of a filter's line. UIKit's, for the one thing SwiftUI's does not say: a
/// Backspace while it is empty, which takes the last value out.
struct FilterTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let label: String
    let prompt: String
    let submit: () -> Void
    let deleteBack: () -> Void

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        // A search reads only straight quotes and a plain minus.
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.returnKeyType = .done
        field.adjustsFontForContentSizeCategory = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.deleteBack = deleteBack
        let style = NimbraTextStyle.body
        let font = UIFont(name: style.fontName, size: style.size) ?? .systemFont(ofSize: style.size)
        field.font = UIFontMetrics(forTextStyle: style.relativeTo.uiTextStyle).scaledFont(for: font)
        field.textColor = UIColor(Color.textPrimary)
        field.tintColor = UIColor(Color.accent)
        field.attributedPlaceholder = NSAttributedString(string: prompt, attributes: [.foregroundColor: UIColor(Color.textFaint)])
        field.accessibilityLabel = label
        if field.text != text { field.text = text }
        // After this update: becoming first responder changes the state it reads.
        if isFocused != field.isFirstResponder {
            let wants = isFocused
            Task { @MainActor in
                guard wants != field.isFirstResponder, field.window != nil else { return }
                if wants { field.becomeFirstResponder() } else { field.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: Field, context: Context) -> CGSize? {
        let size = field.intrinsicContentSize
        return CGSize(width: proposal.width.map { max($0, 0) } ?? size.width, height: size.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Field: UITextField {
        var deleteBack: () -> Void = {}

        override func deleteBackward() {
            if text?.isEmpty ?? true { deleteBack() }
            super.deleteBackward()
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: FilterTextField

        init(parent: FilterTextField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }

        func textFieldDidBeginEditing(_ field: UITextField) { parent.isFocused = true }

        func textFieldDidEndEditing(_ field: UITextField) { parent.isFocused = false }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.submit()
            return false
        }
    }
}
