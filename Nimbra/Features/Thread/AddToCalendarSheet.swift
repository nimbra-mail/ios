import EventKit
import EventKitUI
import SwiftUI

/// Add to Calendar: the system's new event sheet, filled from a calendar invitation
/// (`CalendarInvite`). The person picks the calendar and adds it, or cancels; the sheet is
/// the system's own, so Nimbra asks for no access to the calendars.
struct AddToCalendarSheet: UIViewControllerRepresentable {
    let invite: CalendarInvite
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = invite.title
        event.startDate = invite.start
        event.endDate = invite.end
        event.isAllDay = invite.isAllDay
        event.location = invite.location
        event.notes = invite.notes
        event.url = invite.url
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator { dismiss() }
    }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        private let close: () -> Void

        init(close: @escaping () -> Void) {
            self.close = close
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            close()
        }
    }
}
