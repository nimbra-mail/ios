import NimbraCore
import SwiftUI

/// Scheduled: the Send later messages of an account or of every account of the Space,
/// soonest first, by the day they go. A tap opens one in Compose, where it keeps its time;
/// touch and hold has Send now, Change time and Cancel schedule. No swipes, as on the Mac.
struct ScheduledView: View {
    let list: ScheduledList
    @Environment(AppModel.self) private var app
    @Environment(\.listInset) private var listInset
    @Environment(\.barNamesFolder) private var barNamesFolder
    /// The message whose time is being changed.
    @State private var changing: ScheduledItem?

    var body: some View {
        let items = app.scheduled(in: list)
        ScrollView {
            if items.isEmpty {
                EmptyScheduledView()
                    .containerRelativeFrame(.vertical) { height, _ in height * 0.6 }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(ScheduledGroup.group(items)) { group in
                        Text(verbatim: group.title())
                            .nimbraText(.overline)
                            .foregroundStyle(Color.textFaint)
                            // Level with the bar's title, the rows' inset taken off.
                            .padding(.horizontal, 20 - listInset)
                            .padding(.top, 8)
                            .padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.items) { item in
                            ScheduledLink(item: item) { changing = item }
                                .environment(\.listsEveryAccount, list.account == nil)
                        }
                    }
                }
                .padding(.horizontal, listInset)
                .padding(.bottom, 24)
            }
        }
        .animation(.smooth(duration: 0.3), value: items)
        .pullToRefresh {
            await app.loadScheduled(list)
            await app.loadScheduledPreviews(list, again: true)
            return nil
        }
        .clearsTabBar()
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrolledBarBlur()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bgList.ignoresSafeArea())
        .navigationTitle(Text("Scheduled"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavTitle(title: Text("Scheduled"))
            }
            // The iPhone's bar has it.
            if !barNamesFolder {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        app.isSearching = true
                    } label: {
                        Label { Text("Search") } icon: { Icon(.search) }
                    }
                }
            }
        }
        .task(id: list) { await app.loadScheduled(list) }
        // Who each is to and what it says, as messages come on the list.
        .task(id: items.map(\.id)) { await app.loadScheduledPreviews(list) }
        .sheet(item: $changing) { item in
            SendLaterSheet(subject: item.subject, times: app.sendLaterTimes, isRescheduling: true) { date in
                Task { await app.reschedule(item, to: date) }
            }
        }
    }
}

/// Nothing waits: what comes here, in the Mac's words. Also as the last one goes while the
/// list is open.
private struct EmptyScheduledView: View {
    var body: some View {
        let name = String(localized: "Scheduled")
        VStack(spacing: 6) {
            Text("Nothing in \(name)")
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text("Messages you Send later wait here until they go.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textTertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
