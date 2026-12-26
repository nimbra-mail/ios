import Foundation
import NimbraCore
import Observation
import UIKit

/// Set up from my computer: a code read by the app's own camera, the settings fetched from
/// the computer showing it, then imported as any backup is (`AppModel.importSettingsBackup`).
/// Owned by its screen (`PhoneSetupView`).
///
/// A code only ever comes from the camera, never from a link, a message or the clipboard:
/// one of those could bring someone else's settings.
@Observable
final class PhoneSetupFlow {
    enum Step: Equatable {
        /// The camera looks for a code.
        case scanning
        /// The code was read: reaching the computer, then bringing in what it sent.
        case connecting
        case failed(Failure)
        /// The settings are here, with the accounts they added, each to sign in to.
        case imported([Account.ID])
    }

    /// Why it stopped, each with its way out.
    enum Failure: Equatable {
        /// iOS does not let Nimbra use the camera.
        case camera
        /// The computer did not answer.
        case notFound
        /// It answered, but the settings did not come, or the code was used already.
        case interrupted
        /// The code is from a newer Nimbra.
        case newer
    }

    private(set) var step = Step.scanning
    /// The camera may be shown.
    private(set) var seesCamera = false
    /// What came, shown before it replaces anything here (an iPhone with accounts).
    var pending: PendingBackupImport?
    /// What the import did, and the file it came from (nil from a computer).
    private(set) var done: (name: String?, review: BackupReview)?

    /// The scan under way; what another one brings is dropped.
    @ObservationIgnored private var setup: (any PhoneSetupProtocol)?
    @ObservationIgnored private let camera: CameraAccess
    @ObservationIgnored private let deviceName: String

    init(camera: CameraAccess = .system, deviceName: String = UIDevice.current.name) {
        self.camera = camera
        self.deviceName = deviceName
    }

    /// Asks for the camera, or takes in what was allowed in iOS Settings since.
    func openCamera() async {
        guard step == .scanning || step == .failed(.camera) else { return }
        seesCamera = await camera.request()
        guard step == .scanning || step == .failed(.camera) else { return }
        step = seesCamera ? .scanning : .failed(.camera)
    }

    /// Back to the camera after a failure.
    func scanAgain() {
        guard case .failed = step else { return }
        step = .scanning
    }

    /// Takes a code the camera saw. Any other than a computer's is passed over.
    func scanned(_ code: String, with app: AppModel) async {
        guard step == .scanning, isPhoneSetupCode(text: code), let host = app.host else { return }
        step = .connecting
        let setup = host.engine.phoneSetup()
        self.setup = setup
        let received: Result<Data, any Error>
        do {
            received = .success(try await BlockingWork.run { [deviceName] in try setup.receive(code: code, deviceName: deviceName) })
        } catch {
            received = .failure(error)
        }
        // Left meanwhile: nothing changes here.
        guard self.setup === setup else { return }
        self.setup = nil
        switch received {
        case .success(let bytes):
            guard let pending = await app.reviewReceivedSettings(bytes) else {
                step = .failed(.interrupted)
                return
            }
            await take(pending, with: app)
        case .failure(let error):
            let failure: Failure = switch error as? PhoneSetupError {
            case .NotFound: .notFound
            case .Newer: .newer
            default: .interrupted
            }
            step = .failed(failure)
        }
    }

    /// Imports a backup file instead: the way out when the camera or the network is not one.
    func importFile(_ url: URL, with app: AppModel) async {
        guard case .failed = step, let pending = await app.reviewSettingsBackup(at: url) else { return }
        await take(pending, with: app)
    }

    /// Puts what came in place. The accounts it added are to sign in to next.
    func bring(_ pending: PendingBackupImport, with app: AppModel) async {
        let before = step
        step = .connecting
        guard let review = await app.importSettingsBackup(pending) else {
            // The alert says why.
            step = before == .connecting ? .failed(.interrupted) : before
            return
        }
        done = (pending.name, review)
        let added = Set(review.added.map { $0.lowercased() })
        step = .imported(app.accounts.filter { added.contains($0.email.lowercased()) }.map(\.id))
    }

    /// Stops reaching for the computer: the screen was left.
    func cancel() {
        setup?.cancel()
        setup = nil
    }

    /// An iPhone with no account has nothing to replace: imported at once.
    private func take(_ pending: PendingBackupImport, with app: AppModel) async {
        if app.allAccounts.isEmpty { await bring(pending, with: app) } else { self.pending = pending }
    }

    #if DEBUG
    /// `-PhoneSetup camera|connecting|no-camera|not-found|interrupted|newer|reconnect|one-signed-in|all-signed-in|no-account`:
    /// that screen on the sample accounts, for screenshots (`NimbraApp`).
    static func demo(_ screen: String) -> PhoneSetupFlow {
        let flow = PhoneSetupFlow(camera: CameraAccess { screen != "no-camera" })
        flow.step = switch screen {
        case "connecting": .connecting
        case "no-camera": .failed(.camera)
        case "not-found": .failed(.notFound)
        case "interrupted": .failed(.interrupted)
        case "newer": .failed(.newer)
        case "reconnect", "one-signed-in", "all-signed-in": .imported(SampleData.spaced.map(\.id))
        case "no-account": .imported([])
        default: .scanning
        }
        return flow
    }

    /// `-SetupCode nimbra-setup:…`: a code handed to the camera's screen once, as if the
    /// camera saw it, for the simulator, which has none.
    @ObservationIgnored private var demoCode = UserDefaults.standard.string(forKey: "SetupCode")

    func scanDemoCode(with app: AppModel) async {
        guard seesCamera, let code = demoCode else { return }
        demoCode = nil
        await scanned(code, with: app)
    }
    #endif
}
