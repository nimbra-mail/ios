import CoreGraphics
import Testing
@testable import Nimbra

struct DuoReaderToolbarTests {
    @Test func coverAndOpenLandscapeUseVerticalReaderControls() {
        #expect(DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 466, height: 678), sideInset: 84, isPhone: true
        ))
        #expect(DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 951, height: 669), sideInset: 84, isPhone: true
        ))
    }

    @Test func openPortraitAndOrdinaryDevicesKeepTheirToolbar() {
        #expect(!DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 669, height: 951), sideInset: 84, isPhone: true
        ))
        #expect(!DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 430, height: 932), sideInset: 0, isPhone: true
        ))
        #expect(!DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 956, height: 440), sideInset: 62, isPhone: true
        ))
        #expect(!DuoPosture.usesVerticalReaderToolbar(
            window: CGSize(width: 951, height: 669), sideInset: 84, isPhone: false
        ))
    }
}
