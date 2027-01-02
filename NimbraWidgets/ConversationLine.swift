import AppIntents
import SwiftUI
import WidgetKit

/// A conversation in the Inbox widget: a tap opens it, Done archives it from here, and in a
/// large widget Reply opens Nimbra with the reply begun, as nothing can be typed in a widget.
struct ConversationLine: View {
    let conversation: WidgetSnapshot.Conversation
    /// The one it is in, when the list mixes several.
    let account: WidgetSnapshot.Account?
    let isLarge: Bool
    let face: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Opens(.conversation(conversation.id, replies: false)) { mail }
            PressButton(press: WidgetPress(id: conversation.id)) { symbol("done") }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(String(localized: "Done")), \(conversation.sender)"))
            if isLarge {
                Opens(.conversation(conversation.id, replies: true)) { symbol("reply") }
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "Reply")), \(conversation.sender)"))
            }
        }
        // The last button's circle ends where the lines above do.
        .padding(.trailing, -4)
    }

    private var mail: some View {
        HStack(spacing: 9) {
            Face(initials: conversation.initials, tone: conversation.tone, size: face)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: conversation.sender)
                        .font(.nimbra(13, bold: conversation.isUnread))
                        .foregroundStyle(Ink.first)
                        .layoutPriority(1)
                    if let account {
                        HStack(spacing: 4) {
                            AccountLetter(account: account, size: 14)
                            Text(verbatim: account.short)
                                .font(.nimbra(11))
                                .foregroundStyle(Ink.second)
                        }
                    }
                }
                if !conversation.subject.isEmpty {
                    Text(verbatim: conversation.subject)
                        .font(.nimbra(12))
                        .foregroundStyle(Ink.second)
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: Text {
        let words = [conversation.sender, conversation.subject, account?.name ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return conversation.isUnread ? Text(verbatim: "\(String(localized: "Unread")), \(words)") : Text(verbatim: words)
    }

    /// A button of 28 points, tapped on all the height of its row.
    private func symbol(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: 14, height: 14)
            .foregroundStyle(Ink.first)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Ink.button))
            .frame(width: 36)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
    }
}

/// A button that runs in the app, by the intent this iOS has for it.
private struct PressButton<Label: View>: View {
    let press: WidgetPress
    @ViewBuilder let label: Label

    var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            Button(intent: WidgetPressIntent(press)) { label }
        } else {
            Button(intent: WidgetPressSessionIntent(press)) { label }
        }
        #else
        Button(intent: WidgetPressSessionIntent(press)) { label }
        #endif
    }
}

/// What was just done, with Undo, for a few seconds.
struct UndoLine<Said: ShapeStyle, Press: ShapeStyle>: View {
    let held: WidgetSnapshot.Held
    let said: Said
    let button: Press

    var body: some View {
        HStack(spacing: 5) {
            Image("done")
                .resizable()
                .scaledToFit()
                .frame(width: 12, height: 12)
                .foregroundStyle(said)
                .accessibilityHidden(true)
            Text("Done")
                .foregroundStyle(said)
            PressButton(press: WidgetPress(id: held.id, undoes: true)) {
                Text("Undo")
                    .font(.nimbra(12, bold: true))
                    .foregroundStyle(button)
                    .widgetAccentable()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 10)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityLabel(Text(verbatim: "\(String(localized: "Undo")), \(held.sender)"))
        }
        .font(.nimbra(12))
        .lineLimit(1)
        .frame(height: 18)
    }
}

/// Someone's initials on their colours, as in the app's lists.
struct Face: View {
    let initials: String
    let tone: [String]
    let size: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Text(verbatim: initials)
            .font(.custom("Geist-SemiBold", fixedSize: size * 0.36))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                if mode == .fullColor {
                    Circle().fill(LinearGradient(colors: tone.compactMap(Color.init(hex:)), startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().fill(.white.opacity(0.26))
                }
            }
            .accessibilityHidden(true)
    }
}
