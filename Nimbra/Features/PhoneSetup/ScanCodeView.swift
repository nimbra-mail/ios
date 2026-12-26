import SwiftUI
import VisionKit

/// The camera, edge to edge, with a frame to point at the code and what happens to it; then
/// the same screen while Nimbra reaches the computer (iOS may ask about the local network
/// over it). Always dark, as it is drawn over the camera.
struct ScanCodeView: View {
    let flow: PhoneSetupFlow
    let close: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Scan", leading: .close, action: close)
            Spacer()
            tip
                .padding(.horizontal, 28)
                .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Beside the clock on a Duo, as the words are.
        .background {
            GeometryReader { proxy in
                let side = min(proxy.size.width * 0.63, proxy.size.height * 0.42, 320)
                ScanFrame()
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: side, height: side)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.43)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .ignoresSafeArea(edges: .vertical)
        }
        .background {
            ZStack {
                Color.black
                if flow.seesCamera, DataScannerViewController.isSupported {
                    CodeCamera(isScanning: flow.step == .scanning) { code in
                        Task { await flow.scanned(code, with: app) }
                    }
                    .accessibilityHidden(true)
                }
                // The words stay readable whatever the camera sees.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.55), location: 0), .init(color: .clear, location: 0.2),
                        .init(color: .clear, location: 0.62), .init(color: .black.opacity(0.75), location: 0.88),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        #if DEBUG
        .task(id: flow.seesCamera) { await flow.scanDemoCode(with: app) }
        #endif
    }

    private var tip: some View {
        VStack(spacing: 4) {
            if flow.step == .connecting {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Connecting to your computer…")
                }
                .nimbraText(.bodyMedium)
                .transition(.opacity)
            } else {
                Text("Point at the code on your computer")
                    .nimbraText(.bodyMedium)
                    .transition(.opacity)
            }
            Text("It goes straight over your Wi-Fi, encrypted.")
                .nimbraText(.subhead)
                .foregroundStyle(.white.opacity(0.85))
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
        .accessibilityElement(children: .combine)
        // Room for the frame at the largest sizes.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}

/// The four corners around where the code goes.
private nonisolated struct ScanFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = rect.width * 0.165
        let radius = rect.width * 0.075
        var path = Path()
        for turn in 0..<4 {
            // The top left corner, turned around the middle for the others.
            var corner = Path()
            corner.move(to: CGPoint(x: 0, y: arm))
            corner.addArc(tangent1End: .zero, tangent2End: CGPoint(x: arm, y: 0), radius: radius)
            corner.addLine(to: CGPoint(x: arm, y: 0))
            path.addPath(corner, transform: CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: CGFloat(turn) * .pi / 2)
                .translatedBy(x: -rect.width / 2, y: -rect.height / 2))
        }
        return path
    }
}
