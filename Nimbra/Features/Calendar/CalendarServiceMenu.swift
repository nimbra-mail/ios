import NimbraCore
import SwiftUI

/// Whose calendars to connect, when it is not one of the mail accounts'.
struct CalendarServiceMenu<Name: View>: View {
    let pick: (CalendarService) -> Void
    @ViewBuilder let label: Name

    var body: some View {
        Menu {
            Button("Google Calendar") { pick(.google) }
            Button("Microsoft 365 and Outlook") { pick(.microsoft) }
            Button("Another calendar (CalDAV)") { pick(.calDav) }
        } label: {
            label
        }
        .buttonStyle(.plain)
    }
}
