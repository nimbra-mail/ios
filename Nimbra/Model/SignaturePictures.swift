import Foundation
import ImageIO
import NimbraCore
import SwiftUI

// A picture in a signature (a logo, mostly), beside its text or above it. The engine keeps
// the picture and writes the HTML; a signature is always saved with its `nimbra-sig:`
// address, and only what is shown has the picture itself. The engine puts it in each
// message as it is sent.

/// A signature's picture as the editor lays it out.
nonisolated struct SignaturePicture: Hashable, Sendable {
    /// The width and height of a picture with a size of its own, as the HTML has them.
    nonisolated struct Measure: Hashable, Sendable {
        let width: String
        let height: String
    }

    var kept: KeptSignaturePicture
    /// What it shows, for those who cannot see it.
    var alt = ""
    var placement = SignaturePicturePlacement.beside
    /// Nil: a size of its own, set on a computer, kept until another is chosen.
    var size: SignaturePictureSize? = .medium
    /// What it is shown at while `size` is nil.
    var own: Measure?
}

/// A signature's HTML taken apart for the text editor: its text, and its picture when it
/// has one there.
nonisolated struct SignatureParts: Hashable, Sendable {
    var text: String
    var picture: SignaturePicture?
}

nonisolated enum SignaturePictures {
    /// What a signature's own picture's address starts with.
    static let scheme = "nimbra-sig:"
    /// The largest file a picture is made from (core's `MAX_INPUT`).
    static let limit = 10 * 1024 * 1024
    /// The longest description the engine keeps of a picture.
    static let altLimit = 200

    /// The signature's HTML to save: its text with the picture put in. Memory only.
    static func html(_ text: String, _ picture: SignaturePicture) -> String {
        // An editor with nothing in it holds an empty line.
        let parsed = SignatureHTML.text(from: text, font: .body)
        let isBlank = String(parsed.text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let html = signaturePictureHtml(
            textHtml: parsed.isComplete && isBlank ? "" : text,
            picture: picture.kept,
            alt: picture.alt.trimmingCharacters(in: .whitespacesAndNewlines),
            placement: picture.placement,
            size: picture.size ?? .medium
        )
        // The first size is the picture's: it comes before the text either way.
        guard picture.size == nil, let own = picture.own,
              let found = html.firstMatch(of: #/ width="[0-9]+" height="[0-9]+"/#) else { return html }
        return html.replacingCharacters(in: found.range, with: " width=\"\(own.width)\" height=\"\(own.height)\"")
    }

    /// A saved signature's text and picture, when it is one picture beside its text or above
    /// it; nil for any other, which is edited as HTML. `pixels` is a kept picture's own size.
    static func parts(_ html: String, pixels: (_ src: String) -> (width: Int, height: Int)?) -> SignatureParts? {
        guard let found = laidOut(html, open: besideOpen, middle: besideMiddle, close: besideClose, as: .beside)
            ?? laidOut(html, open: "<div>", middle: "</div>", close: "", as: .above)
        else { return nil }
        let text = found.text
        guard !text.contains(scheme), SignatureHTML.text(from: text, font: .body).isComplete,
              let own = pixels(found.src), own.width > 0, own.height > 0
        else { return nil }
        let kept = KeptSignaturePicture(
            id: String(found.src.dropFirst(scheme.count)), src: found.src, width: UInt32(own.width), height: UInt32(own.height)
        )
        var picture = SignaturePicture(kept: kept, alt: SignatureHTML.decode(found.alt), placement: found.placement)
        // A small picture is the same in more than one size: the middle one first.
        for size in [SignaturePictureSize.medium, .small, .large] {
            picture.size = size
            if Self.html(text, picture) == html { return SignatureParts(text: text, picture: picture) }
        }
        // One at its own size, or whose size is left to the picture, which the editor cannot keep.
        guard let measure = found.measure else { return nil }
        picture.size = nil
        picture.own = measure
        return Self.html(text, picture) == html ? SignatureParts(text: text, picture: picture) : nil
    }

    // As the engine writes them (`signature::clean`), so nothing else is taken for one.
    private static let besideOpen = "<table border=\"0\" cellpadding=\"0\" cellspacing=\"0\"><tbody><tr>"
        + "<td valign=\"middle\" style=\"padding-right:16px\">"
    private static let besideMiddle = "</td><td valign=\"middle\">"
    private static let besideClose = "</td></tr></tbody></table>"

    private struct Found {
        var src: String
        var alt: String
        var measure: SignaturePicture.Measure?
        var text: String
        var placement: SignaturePicturePlacement
    }

    /// `html` as `open`, a kept picture, `middle`, the text and `close`, exactly.
    private static func laidOut(
        _ html: String, open: String, middle: String, close: String, as placement: SignaturePicturePlacement
    ) -> Found? {
        guard html.hasPrefix(open), html.hasSuffix(close) else { return nil }
        let image = #/<img src="(nimbra-sig:[0-9a-f]{64})"(?: alt="([^"]*)")?(?: width="([0-9]+)")?(?: height="([0-9]+)")? style="vertical-align:middle">/#
        guard let match = html.dropFirst(open.count).prefixMatch(of: image) else { return nil }
        let rest = html[match.range.upperBound...]
        guard rest.hasPrefix(middle), rest.count >= middle.count + close.count else { return nil }
        var measure: SignaturePicture.Measure?
        if let width = match.output.3, let height = match.output.4 {
            measure = SignaturePicture.Measure(width: String(width), height: String(height))
        }
        return Found(
            src: String(match.output.1), alt: match.output.2.map(String.init) ?? "", measure: measure,
            text: String(rest.dropFirst(middle.count).dropLast(close.count)), placement: placement
        )
    }

    /// A `data:` image's bytes.
    static func bytes(_ dataUri: String) -> Data? {
        guard let marker = dataUri.range(of: ";base64,") else { return nil }
        let data = Data(base64Encoded: String(dataUri[marker.upperBound...]))
        return data?.isEmpty == false ? data : nil
    }

    /// A picture's size in pixels, from its header.
    static func pixels(_ bytes: Data) -> (width: Int, height: Int)? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (width, height)
    }

    /// A picture's description as it is kept: one line, no longer than the engine takes.
    static func alt(_ typed: String) -> String {
        String(typed.map { $0.isNewline ? " " : $0 }.prefix(altLimit))
    }

    static let unreadable = String(localized: "The file couldn’t be read.")
    static let tooLarge = String(localized: "That file is over 10 MB. Choose a smaller one.")
    static let notSaved = String(localized: "The picture couldn’t be saved on this iPhone.")

    /// Why the engine did not take a picture, in the app's language: its own words are
    /// English, so they are told apart here.
    static func refusal(_ error: MailError) -> String {
        guard case .invalid(let reason) = error else { return notSaved }
        if reason.contains("too detailed") {
            return String(localized: "That picture is too detailed for a signature. A simpler logo works best.")
        }
        if reason.contains("larger than") { return tooLarge }
        return String(localized: "Nimbra can’t use that file. Choose a PNG, JPEG, GIF or WebP picture.")
    }
}

extension AppModel {
    /// What came of choosing a picture: kept, or why not.
    nonisolated enum PictureAdded: Equatable, Sendable {
        case kept(KeptSignaturePicture)
        case refused(String)
    }

    /// Prepares and keeps a picture chosen for a signature (`bytes` nil: the file could not
    /// be read). Disk.
    func addSignaturePicture(_ bytes: Data?) async -> PictureAdded {
        guard let bytes, !bytes.isEmpty else { return .refused(SignaturePictures.unreadable) }
        guard bytes.count <= SignaturePictures.limit else { return .refused(SignaturePictures.tooLarge) }
        guard let host else { return .refused(SignaturePictures.notSaved) }
        do throws(MailError) {
            return .kept(try await host.call { try $0.addSignaturePicture(bytes: bytes) })
        } catch {
            return .refused(SignaturePictures.refusal(error))
        }
    }

    /// A signature's HTML for the text editor (`SignaturePictures.parts`); as it is when it
    /// has no picture there. `pixels` reads a picture's size. Disk.
    func signatureParts(
        _ html: String, pixels: @escaping @Sendable (Data) -> (width: Int, height: Int)? = { SignaturePictures.pixels($0) }
    ) async -> SignatureParts {
        let whole = SignatureParts(text: html, picture: nil)
        guard html.contains(SignaturePictures.scheme) else { return whole }
        let parts = await engine { engine -> SignatureParts? in
            SignaturePictures.parts(html) { src in
                engine.signaturePictureDataUri(src: src).flatMap(SignaturePictures.bytes).flatMap(pixels)
            }
        }
        return (parts ?? nil) ?? whole
    }

    /// The kept picture's bytes, to show. Disk.
    func signaturePictureBytes(_ src: String) async -> Data? {
        let bytes = await engine { $0.signaturePictureDataUri(src: src).flatMap(SignaturePictures.bytes) }
        return bytes ?? nil
    }

    /// A signature's HTML to show, its pictures in it. Never saved. Disk when it has one.
    func signatureShown(_ html: String) async -> String {
        guard html.contains(SignaturePictures.scheme) else { return html }
        return await engine { $0.signatureHtmlShown(html: html) } ?? html
    }
}
