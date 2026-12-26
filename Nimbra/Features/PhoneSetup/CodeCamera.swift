import SwiftUI
import VisionKit

/// The system's scanner (VisionKit), reading QR codes only, without its own guidance or
/// highlights: `ScanCodeView` draws over it. It says what each code reads, and nothing it
/// sees is kept.
struct CodeCamera: UIViewControllerRepresentable {
    /// Off once a code was taken.
    let isScanning: Bool
    let read: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
            recognizesMultipleItems: true, isHighFrameRateTrackingEnabled: false,
            isGuidanceEnabled: false, isHighlightingEnabled: false
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.read = read
        if isScanning, !scanner.isScanning {
            try? scanner.startScanning()
        } else if !isScanning, scanner.isScanning {
            scanner.stopScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(read: read) }

    final class Coordinator: DataScannerViewControllerDelegate {
        var read: (String) -> Void

        init(read: @escaping (String) -> Void) {
            self.read = read
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            tell(addedItems)
        }

        /// A code seen before it could be read.
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            tell(updatedItems)
        }

        private func tell(_ items: [RecognizedItem]) {
            for case .barcode(let code) in items {
                if let text = code.payloadStringValue { read(text) }
            }
        }
    }
}
