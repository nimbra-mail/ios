import SwiftUI

/// A line of what a filter looks for: its label, its values as tags with "or" between them,
/// and the field that adds one. Under a line made from a mail, what the mail offers: its
/// sender's domain, its subject's words. "and" sits on the hairline between two lines.
struct FilterLineView: View {
    let form: FilterForm
    @Binding var line: FilterMatch.Line
    let isFirst: Bool
    @Binding var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 92
    /// Under the chips, room for half of the "and" pill.
    @ScaledMetric(relativeTo: .caption) private var chipsBottom: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The label over the values once there are some.
            if isStacked {
                HStack(spacing: 0) {
                    label
                    Spacer(minLength: 8)
                    removeButton
                }
            }
            if line.kind != .attachment {
                HStack(spacing: 0) {
                    if !isStacked { label.frame(width: labelWidth, alignment: .leading) }
                    values
                    if !isStacked { removeButton }
                }
                .padding(.trailing, isStacked ? 14 : 0)
                .padding(.bottom, isStacked ? 10 : 0)
            }
            suggestions
        }
        .padding(.leading, 16)
        .frame(minHeight: 50)
        .overlay(alignment: .top) {
            if !isFirst { divider }
        }
        .contentShape(.rect)
        .onTapGesture { if line.kind != .attachment { isFocused = true } }
        .animation(.smooth(duration: 0.2), value: line.values)
    }

    private var isStacked: Bool {
        !line.values.isEmpty || line.kind == .attachment || dynamicTypeSize.isAccessibilitySize
    }

    private var label: some View {
        Text(verbatim: line.kind.name)
            .nimbraText(line.kind == .attachment ? .body : .subhead)
            .foregroundStyle(line.kind == .attachment ? Color.textPrimary : Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            // The field says it.
            .accessibilityHidden(line.kind != .attachment)
    }

    private var removeButton: some View {
        Button { form.remove(line.id) } label: {
            Icon(.x, size: 14)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Remove \(line.kind.name)"))
    }

    private var divider: some View {
        Rectangle().fill(Color.borderSubtle)
            .frame(height: 1)
            .overlay {
                Text("and", comment: "Between two lines of a filter: both are needed.")
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1)
                    .background(Color.surfaceRaised, in: .capsule)
                    .overlay { Capsule().strokeBorder(Color.borderSubtle) }
            }
            .padding(.leading, -16)
    }

    // MARK: Values

    private var values: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(Array(line.values.enumerated()), id: \.element) { index, value in
                if index > 0 {
                    Text("or", comment: "Between two values of a filter's field: either is enough.")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                FilterTag(value: value) { line.values.removeAll { $0 == value } }
            }
            field
        }
    }

    private var field: some View {
        HStack(spacing: 4) {
            FilterTextField(
                text: $line.typed, isFocused: $isFocused, label: line.kind.name, prompt: prompt,
                submit: submit, deleteBack: { if !line.values.isEmpty { line.values.removeLast() } }
            )
            .frame(minWidth: 96, minHeight: 44)
            .onChange(of: line.typed) { _, typed in
                // A comma ends a value, unless it is inside quotes.
                if typed.contains(","), !typed.contains("\"") { line.keep() }
            }
            if !line.typed.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { line.keep() } label: {
                    Icon(.plus, size: 16)
                        .foregroundStyle(Color.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Color.accent, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add another"))
            }
        }
    }

    private var prompt: String {
        if !line.values.isEmpty { return String(localized: "Add another") }
        return line.kind == .from ? String(localized: "Name, address or domain")
            : line.kind == .without ? String(localized: "None") : String(localized: "Any")
    }

    /// Return adds what is typed and stays for the next; with nothing typed, it is done.
    private func submit() {
        if line.typed.trimmingCharacters(in: .whitespaces).isEmpty { isFocused = false } else { line.keep() }
    }

    // MARK: From a mail

    @ViewBuilder
    private var suggestions: some View {
        if form.match.lines.first(where: { $0.kind == line.kind })?.id == line.id {
            if line.kind == .from, let domain = form.domain {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    FilterChip(title: Text("Anyone at \(domain)"), isOn: form.hasDomain(line)) { form.toggleDomain(in: line.id) }
                    Color.clear.frame(width: 0, height: 0)
                }
                .padding(.trailing, 14)
                .padding(.bottom, chipsBottom)
            } else if line.kind == .subject, !form.subject.isEmpty {
                subjectWords
            }
        }
    }

    private var subjectWords: some View {
        let picked = form.subject.picked(in: line.values)
        return VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Array(form.subject.words.enumerated()), id: \.offset) { index, word in
                    FilterChip(title: Text(verbatim: word), isOn: picked?.contains(index) == true) { form.tapWord(index, in: line.id) }
                }
                Color.clear.frame(width: 0, height: 0)
            }
            Group {
                if line.values.isEmpty {
                    Text("Tap a word to only match mail with it in the subject.")
                } else {
                    Text("Only mail with \(FilterWords.either(line.values)) in its subject.")
                }
            }
            .nimbraText(.footnote)
            .foregroundStyle(Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.trailing, 14)
        .padding(.bottom, chipsBottom)
    }
}

/// A value of a filter's line, which a tap takes out.
private struct FilterTag: View {
    let value: String
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(verbatim: value)
                    .nimbraText(.subheadMedium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Icon(.x, size: 12)
            }
            .foregroundStyle(Color.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 32)
            .background(Color.surfaceSelected, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Remove \(value)"))
    }
}

/// Something the mail offers to look for: on once it is in the line.
private struct FilterChip: View {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .nimbraText(.subhead)
                .foregroundStyle(isOn ? Color.accent : Color.textPrimary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minHeight: 32)
                .background(isOn ? Color.surfaceSelected : .clear, in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(isOn ? Color.accent.opacity(0.45) : Color.borderSubtle) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
