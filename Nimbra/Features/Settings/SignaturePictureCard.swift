import NimbraCore
import PhotosUI
import SwiftUI
import UIKit

/// The signature's picture (a logo, mostly): added from the system's photo picker, which
/// needs no permission, then where it stands, how large, and what it shows. On the desktop
/// it is put in at the cursor and dragged; here it is beside the text or above it.
struct SignaturePictureCard: View {
    @Binding var picture: SignaturePicture?
    @Environment(AppModel.self) private var app
    @State private var isPicking = false
    @State private var picked: PhotosPickerItem?
    @State private var isAdding = false
    @State private var refusal: String?

    var body: some View {
        GroupCard {
            if let picture {
                laidOut(picture)
            } else {
                addRow
            }
        }
        .padding(.top, 4)
        // The current encoding could be HEIC, which the engine does not read.
        .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images, preferredItemEncoding: .compatible)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            add(item)
        }
        if let refusal {
            Text(verbatim: refusal)
                .nimbraText(.subhead)
                .foregroundStyle(Color.accentRose)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
        } else {
            GroupFootnote("A logo or photo: PNG, JPEG, GIF or WebP. It goes inside each message, not as an attachment.")
        }
    }

    private var addRow: some View {
        Button { isPicking = true } label: {
            ListRow(isAdding ? Text("Adding…") : Text("Add picture…"), icon: .image, divider: false)
        }
        .buttonStyle(.plain)
        .disabled(isAdding)
    }

    @ViewBuilder
    private func laidOut(_ picture: SignaturePicture) -> some View {
        VStack(spacing: 12) {
            KeptPicture(picture: picture)
            SegmentedControl(options: PlacementOption.all, selection: placement) { $0.label }
            SegmentedControl(options: SizeOption.all, selection: size) { $0.label }
        }
        .padding(16)
        FieldRow("Alt text", divider: true) {
            TextField(text: alt, prompt: .fieldPrompt("Describe the picture for people who can’t see it")) { Text("Alt text") }
                .submitLabel(.done)
        }
        Button { self.picture = nil } label: {
            ListRow(Text("Remove picture"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose)
        }
        .buttonStyle(.plain)
    }

    private var placement: Binding<PlacementOption> {
        Binding {
            PlacementOption(value: picture?.placement ?? .beside)
        } set: {
            picture?.placement = $0.value
        }
    }

    /// None is picked while the picture has a size of its own.
    private var size: Binding<SizeOption> {
        Binding {
            SizeOption(value: picture?.size)
        } set: {
            picture?.size = $0.value
            picture?.own = nil
        }
    }

    private var alt: Binding<String> {
        Binding {
            picture?.alt ?? ""
        } set: {
            picture?.alt = SignaturePictures.alt($0)
        }
    }

    private func add(_ item: PhotosPickerItem) {
        isAdding = true
        refusal = nil
        Task {
            defer { isAdding = false }
            // A HEIC all the same comes back as JPEG.
            let bytes = await Attachments.photos([item]).first?.bytes
            switch await app.addSignaturePicture(bytes) {
            case .kept(let kept):
                picture = SignaturePicture(kept: kept)
            case .refused(let reason):
                refusal = reason
                AccessibilityNotification.Announcement(reason).post()
            }
        }
    }
}

private nonisolated struct PlacementOption: Hashable, Identifiable {
    let value: SignaturePicturePlacement
    var id: Self { self }

    static let all = [PlacementOption(value: .beside), PlacementOption(value: .above)]

    var label: Text {
        switch value {
        case .beside: Text("Beside text")
        case .above: Text("Above text")
        }
    }
}

private nonisolated struct SizeOption: Hashable, Identifiable {
    /// Nil for a size of its own, which is not among the options.
    let value: SignaturePictureSize?
    var id: Self { self }

    static let all = [SizeOption(value: .small), SizeOption(value: .medium), SizeOption(value: .large)]

    var label: Text {
        switch value {
        case .small: Text("Small")
        case .medium: Text("Medium")
        case .large: Text("Large")
        case nil: Text(verbatim: "")
        }
    }
}

/// The picture itself, no larger than its own pixels.
private struct KeptPicture: View {
    let picture: SignaturePicture
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: min(96, CGFloat(picture.kept.height) / displayScale))
                    .accessibilityLabel(name)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 40)
        .task(id: picture.kept.src) {
            image = await app.signaturePictureBytes(picture.kept.src).flatMap { UIImage(data: $0) }
        }
    }

    private var name: Text {
        picture.alt.isEmpty ? Text("Picture") : Text(verbatim: picture.alt)
    }
}

/// A signature with a picture as it is sent, in the same locked-down view a message is read
/// in. Images from the web stay out, as everywhere until they are asked for.
struct SignaturePicturePreview: View {
    let html: String
    @Environment(AppModel.self) private var app
    @State private var shown: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let shown {
                MailHTMLView(html: shown, images: false, open: { _ in })
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task(id: html) { shown = await app.signatureShown(html) }
    }
}
