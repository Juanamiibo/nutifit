import XCTest

/// Phase 9: the Profile tab offers the shared recipe folder and backups.
/// (Choosing the iCloud Drive folder itself uses the system picker, which is
/// covered by the data tests and the manual test plan.)
final class SharingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testProfileOffersSharedFolderAndBackup() {
        let app = XCUIApplication.launchWithProfile()
        app.tabBars.firstMatch.buttons["Profile"].tap()

        let choose = app.buttons["chooseFolderButton"]
        app.scrollUntilVisible(choose)
        XCTAssertTrue(choose.exists, "Without a folder the library is only on this iPhone")
        XCTAssertFalse(app.buttons["syncNowButton"].exists)

        let backup = app.buttons["Back Up Now…"]
        app.scrollUntilVisible(backup)
        XCTAssertTrue(backup.exists)
        XCTAssertTrue(app.buttons["Restore from Backup…"].exists)
    }
}
