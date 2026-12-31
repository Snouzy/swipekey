import XCTest
@testable import SwipeKeyCore

final class SecureInputTests: XCTestCase {
    func testReadsTheSession() {
        XCTAssertTrue(SecureInput.isOn(in: ["kCGSSessionSecureInputPID": 44142]))
        XCTAssertFalse(SecureInput.isOn(in: ["kCGSSessionUserIDKey": 501]))
        XCTAssertFalse(SecureInput.isOn(in: ["kCGSSessionSecureInputPID": 0]))
        XCTAssertFalse(SecureInput.isOn(in: [:]))
    }

    func testTypingAPasswordTellsNothing() {
        var watch = SecureInputWatch(patience: 3)
        XCTAssertNil(watch.update(isOn: true, at: 10))
        XCTAssertNil(watch.update(isOn: true, at: 12.9))
        XCTAssertFalse(watch.isBlocked)
        XCTAssertNil(watch.update(isOn: false, at: 13))
        // The next one starts from zero.
        XCTAssertNil(watch.update(isOn: true, at: 14))
        XCTAssertFalse(watch.isBlocked)
    }

    func testALongBlockIsToldOnceThenItsEnd() {
        var watch = SecureInputWatch(patience: 3)
        XCTAssertNil(watch.update(isOn: true, at: 10))
        XCTAssertEqual(watch.update(isOn: true, at: 13), .blocked)
        XCTAssertTrue(watch.isBlocked)
        XCTAssertNil(watch.update(isOn: true, at: 14))
        XCTAssertEqual(watch.update(isOn: false, at: 50), .freed(after: 40))
        XCTAssertFalse(watch.isBlocked)
        XCTAssertNil(watch.update(isOn: false, at: 51))
    }

    func testRecognizesTestBrowsers() {
        XCTAssertTrue(TestBrowsers.isTestBrowser("/Users/me/Library/Caches/ms-playwright/x/chrome-headless-shell"))
        XCTAssertTrue(TestBrowsers.isTestBrowser("/x/chrome-headless-shell-real"))
        XCTAssertTrue(TestBrowsers.isTestBrowser("/x/headless_shell"))
        XCTAssertFalse(TestBrowsers.isTestBrowser("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"))
        XCTAssertFalse(TestBrowsers.isTestBrowser("/x/chrome-headless-shell-mac-arm64/node"))
    }

    func testTestFoldersAreShortAndSaidOnce() {
        XCTAssertEqual(
            TestBrowsers.tidy(["/Users/me/dev/b", "/", "/Users/me/dev/a", "/Users/me/dev/b", "", "/Users/meg/c"], home: "/Users/me"),
            ["~/dev/a", "~/dev/b", "/Users/meg/c"])
    }
}
