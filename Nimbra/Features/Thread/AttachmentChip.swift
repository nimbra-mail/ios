import NimbraCore
import SwiftUI
import UniformTypeIdentifiers

/// A file under a message: its tile, name, kind and size. Tapping it downloads it into a
/// protected file and opens it in Quick Look (which can share it); holding it offers
/// Quick Look and Share. A calendar invitation (.ics) opens Add to Calendar instead, the
/// system's event sheet filled from it (desktop #428), and keeps Quick Look in its menu.
struct AttachmentChip: View {
    let attachment: Attachment
    let thread: MailThread.ID
    /// Shows the downloaded file in Quick Look.
    let preview: (URL) -> Void
    @Environment(AppModel.self) private var app
    @State private var isDownloading = false
    /// The invitation being added to a calendar, its sheet up.
    @State private var invite: CalendarInvite?

    private var isInvite: Bool {
        CalendarInvite.isInvite(name: attachment.name, mime: attachment.mime)
    }

    var body: some View {
        Button {
            if isInvite { addToCalendar() } else { open() }
        } label: { chip }
            .buttonStyle(.plain)
            .disabled(isDownloading)
            .contextMenu {
                if isInvite {
                    Button(action: addToCalendar) {
                        Label { Text("Add to Calendar") } icon: { Icon(.calendar) }
                    }
                }
                Button(action: open) {
                    Label { Text("Quick Look") } icon: { Icon(.eye) }
                }
                ShareLink(item: download, preview: SharePreview(Text(verbatim: attachment.name)))
            }
            .accessibilityHint(hint)
            .sheet(isPresented: isAdding) {
                if let invite { AddToCalendarSheet(invite: invite).ignoresSafeArea() }
            }
    }

    /// "PDF", or what an OpenPGP key is rather than "ASC".
    private var kind: String {
        isOpenpgpKeyFile(mime: attachment.mime) ? String(localized: "OpenPGP key") : attachment.kind
    }

    private var hint: Text {
        isInvite ? Text("Adds the event to your calendar") : Text("Opens the file")
    }

    /// Add to Calendar is up while there is an invitation to add.
    private var isAdding: Binding<Bool> {
        Binding { invite != nil } set: { if !$0 { invite = nil } }
    }

    private var chip: some View {
        HStack(spacing: 12) {
            Group {
                if isDownloading {
                    ProgressView().tint(Color.onAccent)
                } else {
                    Icon(.file, size: 18)
                }
            }
            .foregroundStyle(Color.onAccent)
            .frame(width: 36, height: 36)
            .background(Color.accentRose, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: attachment.name)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: "\(kind) · \(attachment.size.formatted(.byteCount(style: .file)))")
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.surfaceHover, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderSubtle))
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func open() {
        guard !isDownloading else { return }
        isDownloading = true
        Task {
            defer { isDownloading = false }
            if let url = await app.attachmentFile(attachment, in: thread) { preview(url) }
        }
    }

    /// Downloads the invitation and opens Add to Calendar with its event; a file with no
    /// event in it opens in Quick Look.
    private func addToCalendar() {
        guard !isDownloading else { return }
        isDownloading = true
        Task {
            defer { isDownloading = false }
            // Read from memory: no file is written for it.
            guard let data = await app.attachmentData(attachment, in: thread) else { return }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            if let found = text.flatMap(CalendarInvite.parse) {
                invite = found
            } else if let url = app.attachmentFile(data, of: attachment, in: thread) {
                preview(url)
            }
        }
    }

    /// The file for the share sheet, downloaded when it is shared; one of an encrypted message
    /// from memory.
    private var download: AttachmentDownload {
        AttachmentDownload(name: attachment.name, isSealed: attachment.isSealed) { [app, attachment, thread] in
            guard let data = await app.attachmentData(attachment, in: thread) else { throw CocoaError(.fileReadUnknown) }
            return data
        } fetchFile: { [app, attachment, thread] in
            guard let url = await app.attachmentFile(attachment, in: thread) else { throw CocoaError(.fileReadUnknown) }
            return url
        }
    }
}

/// An attachment as the share sheet takes it, fetched only once shared: its file, or for one
/// that came in an encrypted message its bytes, so Nimbra writes none of it to the disk (what
/// the person shares it with keeps its own copy).
nonisolated struct AttachmentDownload: Transferable {
    let name: String
    let isSealed: Bool
    let fetchData: @Sendable () async throws -> Data
    let fetchFile: @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .data) { item in
            try await item.fetchData()
        }
        .suggestedFileName { $0.name }
        .exportingCondition { $0.isSealed }
        FileRepresentation(exportedContentType: .data) { item in
            SentTransferredFile(try await item.fetchFile())
        }
        .suggestedFileName { $0.name }
        .exportingCondition { !$0.isSealed }
    }
}
