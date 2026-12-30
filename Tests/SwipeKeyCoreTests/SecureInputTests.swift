import XCTest
@testable import SwipeKeyCore

final class SecureInputTests: XCTestCase {
    func testReadsTheHolderFromTheSession() {
        XCTAssertEqual(SecureInput.holder(in: ["kCGSSessionSecureInputPID": 44142]), 44142)
        XCTAssertNil(SecureInput.holder(in: ["kCGSSessionUserIDKey": 501]))
        XCTAssertNil(SecureInput.holder(in: ["kCGSSessionSecureInputPID": 0]))
        XCTAssertNil(SecureInput.holder(in: [:]))
    }

    func testTypingAPasswordTellsNothing() {
        var watch = SecureInputWatch(patience: 3)
        XCTAssertNil(watch.update(holder: 7, at: 10))
        XCTAssertNil(watch.update(holder: 7, at: 12.9))
        XCTAssertNil(watch.blocker)
        XCTAssertNil(watch.update(holder: nil, at: 13))
        // The next hold starts from zero.
        XCTAssertNil(watch.update(holder: 7, at: 14))
        XCTAssertNil(watch.blocker)
    }

    func testALongHoldIsToldOnceThenItsEnd() {
        var watch = SecureInputWatch(patience: 3)
        XCTAssertNil(watch.update(holder: 7, at: 10))
        XCTAssertEqual(watch.update(holder: 7, at: 13), .blocked(by: 7))
        XCTAssertEqual(watch.blocker, 7)
        XCTAssertNil(watch.update(holder: 7, at: 14))
        XCTAssertEqual(watch.update(holder: nil, at: 50), .freed(after: 40))
        XCTAssertNil(watch.blocker)
        XCTAssertNil(watch.update(holder: nil, at: 51))
    }

    func testAnotherAppTakingOverIsNamedRightAway() {
        var watch = SecureInputWatch(patience: 3)
        XCTAssertNil(watch.update(holder: 7, at: 0))
        XCTAssertNil(watch.update(holder: 8, at: 2))
        XCTAssertEqual(watch.update(holder: 8, at: 3), .blocked(by: 8))
        XCTAssertEqual(watch.update(holder: 7, at: 4), .blocked(by: 7))
        XCTAssertEqual(watch.update(holder: nil, at: 6), .freed(after: 6))
    }
}
