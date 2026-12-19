import SwiftUI
import Testing
import UIKit
@testable import Nimbra

@MainActor
struct InboxHeaderLayoutTests {
    @Test func duoHeaderKeepsTheKitHeightAtStandardTextSize() {
        let height = headerHeight(reservesSpace: true, textSize: .large)
        #expect(height == FloatingChrome.itemSize)
    }

    @Test func duoHeaderMakesRoomForLargeText() {
        let height = headerHeight(reservesSpace: true, textSize: .accessibility5)
        #expect(height > FloatingChrome.itemSize)
        #expect(height.isFinite)
    }

    @Test func compactHeaderKeepsItsExistingHeight() {
        let height = headerHeight(reservesSpace: false, textSize: .large)
        #expect(height == FloatingChrome.itemSize)
    }

    private func headerHeight(reservesSpace: Bool, textSize: DynamicTypeSize) -> CGFloat {
        let view = InboxHeaderRow(header: InboxHeader(reservesSpace: reservesSpace)) {
        } listLeading: {
            InboxToolbar.Account()
        } listTitle: {
            NavTitle(
                title: Text("Inbox"), subtitle: Text("Wednesday 16 Dec"),
                wrapsAtAccessibilitySizes: reservesSpace
            )
        } listFirst: {
            InboxToolbar.Search()
        } listSecond: {
            InboxToolbar.More()
        }
        .environment(AppModel.sample())
        .environment(\.inboxHeaderIsNarrow, true)
        .environment(\.inboxHeaderTitleLeads, true)
        .dynamicTypeSize(textSize)
        .frame(width: 300)
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(in: CGSize(width: 300, height: 1000)).height
    }
}
