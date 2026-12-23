import NimbraCore
import SwiftUI

/// A list row's avatar for the people it names: one face, or two when two people write, the
/// latest in front at the bottom, ringed in the list's colour. Each shows the picture their
/// mail may: only the row's own sender was vouched for (or not) by it.
struct RowFaces: View {
    let people: RowPeople
    let thread: MailThread
    /// Listed in Sent or Drafts: the account's own copies.
    let ownCopies: Bool
    let size: CGFloat

    private static let ring: CGFloat = 1.5

    var body: some View {
        let faces = people.faces
        if faces.count > 1 {
            ZStack {
                face(faces[1], size: size * 0.75)
                    .frame(width: size, height: size, alignment: .topLeading)
                face(faces[0], size: size * 0.75)
                    .padding(Self.ring)
                    .background(Color.bgList, in: .circle)
                    .offset(x: Self.ring, y: Self.ring)
                    .frame(width: size, height: size, alignment: .bottomTrailing)
            }
            .frame(width: size, height: size)
        } else if let one = faces.first {
            face(one, size: size)
        }
    }

    private func face(_ one: RowPeople.Named, size: CGFloat) -> some View {
        let sender = thread.sender?.email ?? ""
        let isSender = one.person.email.caseInsensitiveCompare(sender) == .orderedSame
        return SenderAvatar(
            person: one.person,
            authenticity: isSender ? thread.authenticity : .unknown,
            ownCopy: ownCopies && (isSender || one.isOwn),
            size: size
        )
    }
}
