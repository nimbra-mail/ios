import NimbraCore
import SwiftUI

/// What can be done to the threads picked, in one Liquid Glass capsule at the tab bar's
/// place (the tab bar slides away under it, as under a thread's action bar), as icons:
/// Done (Move to inbox in Done, Spam and Trash), read or unread, star or unstar, Move to
/// (one account's threads), Trash (Delete forever in Trash), and More with Label, Snooze
/// and Report spam where they apply, by the same rules as one thread's (`BulkOptions`).
/// Each runs as one job on all of them (`AppModel+BulkActions`); nothing picked, they wait.
struct SelectionActionBar: View {
    /// Centred on the tab bar's pill (the iPhone's tabs), else over the list's foot.
    var sitsOnTabBar = true
    @Binding var labelling: LabelRequest?
    @Binding var snoozing: Bool
    @Binding var deleting: [MailThread.ID]?
    @Environment(AppModel.self) private var app
    /// Beside a narrow list (an iPhone Duo's open portrait): narrower actions.
    @Environment(\.threadActionsAreCompact) private var isCompact

    var body: some View {
        let options = app.bulkOptions
        let picked = app.selectedThreads.map(\.id)
        HStack(spacing: 0) {
            if let options {
                if let primary = options.primary {
                    if case .restore = primary {
                        action("Move to inbox", .inbox) { act(primary) }
                    } else {
                        action("Mark done", .done) { act(primary) }
                    }
                }
                if options.read == .markRead {
                    action("Mark as read", .mailOpen) { act(.apply(.markRead)) }
                } else {
                    action("Mark as unread", .mailDot) { act(.apply(.markUnread)) }
                }
                if options.star == .star {
                    action("Star", .star) { act(.apply(.star)) }
                } else {
                    action("Remove star", .starMinus) { act(.apply(.unstar)) }
                }
                if options.account != nil {
                    action("Move to…", .folder) { labelling = LabelRequest(threads: picked, mode: .move) }
                }
                if options.deletesForever {
                    action("Delete forever", .trash) { deleting = picked }
                } else {
                    action("Move to trash", .trash) { act(.apply(.trash)) }
                }
                if options.canLabel || options.canSnooze || options.canReportSpam {
                    more(options, picked: picked)
                }
            }
        }
        .disabled(picked.isEmpty)
        .padding(.horizontal, Self.horizontalInset)
        .padding(.vertical, Self.verticalInset)
        .glassEffect(.regular.interactive(), in: .capsule)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Self.sideMargin)
        // On the tab bar's pill, as the thread's action bar sits (`ThreadActionBar`).
        .offset(y: sitsOnTabBar ? Self.height / 2 - Self.pillCenterOverSafeArea : 0)
        .padding(.bottom, sitsOnTabBar ? 0 : Self.footGap)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Actions on selected conversations"))
    }

    private func more(_ options: BulkOptions, picked: [MailThread.ID]) -> some View {
        Menu {
            if options.canLabel {
                Button("Label…") { labelling = LabelRequest(threads: picked, mode: .label) }
            }
            if options.canSnooze {
                Button("Snooze…") { snoozing = true }
            }
            if options.canReportSpam {
                Button("Report spam", role: .destructive) { act(.apply(.spam)) }
            }
        } label: {
            ActionGlyph(icon: .more, width: width)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More"))
    }

    private func act(_ action: BulkAction) {
        Task { await app.actOnSelection(action) }
    }

    /// An icon only; its name is what VoiceOver says.
    private func action(_ title: LocalizedStringKey, _ icon: NimbraIcon, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            ActionGlyph(icon: icon, width: width)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    /// The widest an action is: they narrow to `compactWidth` in a narrow column.
    private var width: CGFloat {
        isCompact ? Self.compactWidth : Self.actionWidth
    }

    /// Up to six, so a little narrower than the thread's five.
    private static let actionWidth: CGFloat = 56
    private static let compactWidth: CGFloat = 44
    private static let actionHeight: CGFloat = 48
    private static let horizontalInset: CGFloat = 5
    private static let verticalInset: CGFloat = 4
    private static var height: CGFloat { actionHeight + 2 * verticalInset }
    /// As `ThreadActionBar`'s: the tab bar pill's centre over the bottom safe area's edge.
    private static let pillCenterOverSafeArea: CGFloat = 18
    /// Over a list's foot with no tabs (the iPad's).
    private static let footGap: CGFloat = 8
    /// Clear of the column's edges.
    private static let sideMargin: CGFloat = 8

    /// The glyph, faint while nothing is picked.
    private struct ActionGlyph: View {
        let icon: NimbraIcon
        let width: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Icon(icon, size: 22)
                .foregroundStyle(isEnabled ? Color.textPrimary : Color.textFaint)
                // Narrower in a column too narrow for all of them at full width.
                .frame(minWidth: SelectionActionBar.compactWidth, idealWidth: width, maxWidth: width)
                .frame(height: SelectionActionBar.actionHeight)
                .contentShape(.capsule)
        }
    }
}
