import NimbraCore
import SwiftUI

/// The field at the top of Snooze and Send later to type a time in ("7d", "fri 4pm"), as the
/// Mac's menus have: under it what was understood and when exactly that is, to tap (or Done
/// on the keyboard), else forms that can be typed. VoiceOver says the guess as it changes.
struct TypedTimeCard: View {
    let pick: (Date) -> Void
    private let reader = SnoozeText()
    @State private var typed = ""

    var body: some View {
        let guess = reader.read(typed)
        GroupCard {
            field
            Divider().overlay(Color.borderSubtle)
            // Always as tall, so the times below stay put as one types.
            Group {
                if let guess {
                    Button(action: pickTyped) { understood(guess) }
                        .buttonStyle(.plain)
                } else {
                    hint
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        }
        .onChange(of: guess?.label) { _, label in
            guard let label else { return }
            AccessibilityNotification.Announcement(label.text).post()
        }
    }

    private var isTyped: Bool {
        !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var field: some View {
        HStack(spacing: 12) {
            Icon(.pencil).foregroundStyle(Color.textSecondary)
            TextField(text: $typed, prompt: prompt) { Text("Type a time") }
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .tint(Color.accent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(pickTyped)
            if !typed.isEmpty {
                Button { typed = "" } label: {
                    Icon(.x, size: 16)
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
    }

    private var prompt: Text {
        Text("Type a time, like \(reader.examples(brief: true))").foregroundStyle(Color.textTertiary)
    }

    private func understood(_ guess: SnoozeGuess) -> some View {
        HStack(spacing: 12) {
            Icon(.clock).foregroundStyle(Color.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: guess.label.text)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: SnoozeText.exact(Date(milliseconds: guess.atMs)))
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(.rect)
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 1) {
            if isTyped {
                Text("Not a time")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.accentRose)
            }
            Text("Try \(reader.examples(brief: false))")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// Read again as it is picked: "10m" counts from then, and a time gone by is none.
    private func pickTyped() {
        guard let guess = reader.read(typed) else { return }
        pick(Date(milliseconds: guess.atMs))
    }
}
