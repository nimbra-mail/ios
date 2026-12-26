import SwiftUI

/// The line first in an inbox while someone writes for the first time: their faces, how many
/// they are, and the way to Gatekeeper. Nothing when nobody waits.
struct GatekeeperLine: View {
    let key: ListingKey?
    /// Over Inbox zero's sky: on a card, so it reads at any time of day.
    var overZero = false
    @Environment(AppModel.self) private var app
    @Environment(\.gatekeeper) private var gatekeeper

    var body: some View {
        let senders = app.waitingSenders(in: key)
        Group {
            if let gatekeeper, !senders.isEmpty, !app.isSelecting(in: key) {
                Button(action: gatekeeper.open) { line(senders) }
                    .buttonStyle(.plain)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.3), value: senders.map(\.id))
    }

    private func line(_ senders: [MailThread]) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: -Self.overlap) {
                ForEach(senders.prefix(3)) { thread in
                    if let person = thread.sender {
                        SenderAvatar(person: person, authenticity: thread.authenticity, size: Self.faceSize)
                            .padding(Self.ring)
                            .background(Color.bgList, in: .circle)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Gatekeeper")
                    .nimbraText(.sender)
                    .foregroundStyle(Color.textPrimary)
                Text("\(senders.count) new senders to answer")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ListRowChevron()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .background {
            if overZero { RoundedRectangle(cornerRadius: 18).fill(Color.bgList).padding(.horizontal, 8) }
        }
        .overlay(alignment: .bottom) {
            if !overZero { Divider().overlay(Color.borderSubtle) }
        }
        .accessibilityElement(children: .combine)
    }

    private static let faceSize: CGFloat = 26
    private static let ring: CGFloat = 2
    private static let overlap: CGFloat = 9
}
