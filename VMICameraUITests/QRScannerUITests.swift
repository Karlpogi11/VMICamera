//
//  QRScannerUITests.swift
//  VMICameraUITests
//
//  Verifies the QR scanner opens from SetupView and that its close button works.
//

import XCTest

final class QRScannerUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Opens the scanner from the Reference / AR field and dismisses it with the
    /// X button. Runs on the simulator, where the scanner shows its
    /// "no camera available" state, so this covers the chrome and the
    /// dismissal path rather than decoding.
    @MainActor
    func testScannerOpensAndClosesWithXButton() throws {
        let app = XCUIApplication()
        app.launch()

        let newSession = app.buttons["New"]
        XCTAssertTrue(newSession.waitForExistence(timeout: 10), "Library home should load")
        newSession.tap()

        let scanButton = app.buttons["setupScanQR"]
        XCTAssertTrue(scanButton.waitForExistence(timeout: 10), "QR button should be in the Reference / AR card")
        scanButton.tap()

        let closeButton = app.buttons["qrScannerClose"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 10), "Scanner should present full screen")

        // The close button must be reachable, not buried under the status bar.
        XCTAssertTrue(closeButton.isHittable, "Close button should be hittable")

        closeButton.tap()

        XCTAssertTrue(
            closeButton.waitForNonExistence(timeout: 5),
            "Close button should dismiss the scanner"
        )
        XCTAssertTrue(
            scanButton.waitForExistence(timeout: 5),
            "Should return to the Setup form"
        )
    }
}

private extension XCUIElement {
    func waitForNonExistence(timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
