import SwiftUI

/// The first-sync card over a listing (`AppModel.firstSync(for:)`), only while the app is
/// in front, fading in and out.
struct FirstSyncNotice: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    let key: ListingKey?
    var bottomGap = ToastView.gapAboveBar

    var body: some View {
        let service = scenePhase == .active ? app.firstSync(for: key) : nil
        ZStack {
            if let service {
                FirstSyncCard(service: service, bottomGap: bottomGap)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: service)
    }
}
