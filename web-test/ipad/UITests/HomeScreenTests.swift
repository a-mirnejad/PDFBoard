import XCTest

/// Installs the web app on the simulator's Home Screen the way a person does, then uses it with real touches.
final class HomeScreenTests: XCTestCase {
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/ipad/\(name).png"))
    }

    func note(_ text: String) {
        print("NOTE " + text)
    }

    func dump(_ app: XCUIApplication, _ name: String) {
        shot(name)
        try? app.debugDescription.write(toFile: "/tmp/ipad/\(name).txt", atomically: true, encoding: .utf8)
    }

    func press(_ app: XCUIApplication, _ labels: [String], wait: TimeInterval = 8, last: Bool = false) -> Bool {
        let any = NSPredicate(format: "label IN %@ OR identifier IN %@", labels, labels)
        let found = app.descendants(matching: .any).matching(any)
        guard found.firstMatch.waitForExistence(timeout: wait) else { return false }
        let order = last ? Array((0..<found.count).reversed()) : Array(0..<found.count)
        for i in order where found.element(boundBy: i).isHittable {
            found.element(boundBy: i).tap()
            return true
        }
        found.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    /// XCTest waits a minute for Safari to stand still, which it never does; this skips that wait.
    override class func setUp() {
        guard let type = NSClassFromString("XCUIApplicationProcess") else { return }
        let one: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let two: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        for (name, block) in [("waitForQuiescenceIncludingAnimationsIdle:", one as Any), ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", two as Any)] {
            if let method = class_getInstanceMethod(type, NSSelectorFromString(name)) { method_setImplementation(method, imp_implementationWithBlock(block)) }
        }
    }

    func tell(_ path: String) {
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: URL(string: "http://localhost:8200/" + path)!) { _, _, _ in done.fulfill() }.resume()
        wait(for: [done], timeout: 10)
    }

    func testInstalledApp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.system.open(URL(string: "http://localhost:8200/")!)
        sleep(8)
        _ = press(safari, ["Continue", "Not Now"], wait: 2)
        shot("01-safari")
        if !press(safari, ["ShareButton", "Share"]) { dump(safari, "fail-share"); XCTFail("share"); return }
        sleep(3)
        if !press(safari, ["Add to Home Screen"], wait: 4) {
            _ = press(safari, ["More", "View More"], wait: 3, last: true)
            sleep(2)
            if !press(safari, ["Add to Home Screen"], wait: 4) {
                dump(safari, "02-more")
                safari.swipeUp()
                if !press(safari, ["Add to Home Screen"], wait: 4) { dump(safari, "fail-add"); XCTFail("add"); return }
            }
        }
        sleep(3)
        shot("02-add")
        if !press(safari, ["Add"]) && !press(board, ["Add"], wait: 3) { dump(safari, "fail-add2"); XCTFail("add2"); return }
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(3)
        shot("03-home")
        let icons = board.icons.matching(NSPredicate(format: "label == 'PDF Board'"))
        func ready() -> XCUIElement? { (0..<icons.count).map { icons.element(boundBy: $0) }.first { $0.isHittable } }
        for _ in 0..<4 where ready() == nil { board.swipeLeft(); sleep(2) }
        guard let icon = ready() else { dump(board, "fail-icon"); XCTFail("icon"); return }
        shot("03-icon")
        icon.tap()
        sleep(5)
        shot("03-upright")
        for _ in 0..<4 where board.frame.width < board.frame.height {
            XCUIDevice.shared.orientation = .portrait
            sleep(1)
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(3)
        }
        sleep(4)
        shot("04-start")
        if ProcessInfo.processInfo.environment["TOP_ONLY"] != nil {
            // An app installed from the old version, then updated: which layout keeps its top clear?
            for look in ["now", "gap", "scroll", "sticky", "strip"] {
                tell("use/" + look)
                let web = XCUIApplication(bundleIdentifier: "com.apple.webapp")
                web.terminate()
                sleep(1)
                XCUIDevice.shared.press(.home)
                sleep(2)
                guard let again = ready() else { dump(board, "fail-again-" + look); continue }
                again.tap()
                sleep(5)
                shot("top-\(look)-start")
                _ = press(web, ["Guide"])
                sleep(3)
                shot("top-\(look)")
            }
            return
        }

        // Touches go through the screen itself.
        let web = XCUIApplication(bundleIdentifier: "com.apple.webapp")
        let app = web.state == .runningForeground ? web : board
        note("web app process: \(web.state.rawValue)")
        dump(app, "05-tree")
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        XCTAssert(press(app, ["Guide"]), "Guide")
        sleep(3)
        shot("06-guide")
        at(0.8, 0.6).tap(); sleep(1)
        shot("07-after-right-tap")
        note("frame \(app.frame)")
        at(0.7, 0.6).press(forDuration: 0.01, thenDragTo: at(0.3, 0.6), withVelocity: XCUIGestureVelocity(2500), thenHoldForDuration: 0); sleep(1)
        shot("07-swiped-left")
        at(0.3, 0.6).press(forDuration: 0.01, thenDragTo: at(0.7, 0.6), withVelocity: XCUIGestureVelocity(2500), thenHoldForDuration: 0); sleep(1)
        // XCTest's own double tap reaches the page as one touch, so this sends two quick taps.
        let spot = at(0.5, 0.6)
        spot.tap(); spot.tap(); sleep(1)
        shot("07-double-tap")
        spot.tap(); spot.tap(); sleep(1)
        shot("07-double-tap-again")
        XCTAssert(press(app, ["Full screen"]), "Full screen")
        sleep(5)
        shot("08-full")
        at(0.5, 0.8).press(forDuration: 0.02, thenDragTo: at(0.5, 0.45), withVelocity: .fast, thenHoldForDuration: 0); sleep(1)
        shot("09-swiped-up")
        XCTAssert(press(app, ["Full screen"]), "Full screen again")
        sleep(4)
        at(0.45, 0.6).tap(); sleep(1)
        shot("10-full-middle-tap")
        XCTAssert(press(app, ["Leave full screen"]), "Leave full screen")
        sleep(1)
        shot("11-left-full")
        for _ in 0..<4 { _ = press(app, ["Zoom in"]) }
        sleep(1)
        shot("12-zoomed")
        at(0.6, 0.8).press(forDuration: 0.05, thenDragTo: at(0.3, 0.4)); sleep(1)
        shot("13-moved")
        app.windows.firstMatch.pinch(withScale: 0.4, velocity: -1); sleep(1)
        shot("14-pinched")
        _ = press(app, ["Fit the page"])
        for round in 1...2 {
            // The first time with sound, the second without.
            if round == 2 { _ = press(app, ["Close"], wait: 3); _ = press(app, ["Sound on"], wait: 3) }
            XCTAssert(press(app, ["Record"]), "Record \(round)")
            if round == 1 { sleep(2); if !press(app, ["Allow"], wait: 4) { _ = press(board, ["Allow", "OK"], wait: 4) }; sleep(2); _ = press(board, ["Allow", "OK"], wait: 2) }
            sleep(6)
            shot("15-recording-\(round)")
            _ = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop'")).firstMatch.waitForExistence(timeout: 3)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop'")).firstMatch.tap()
            sleep(5)
            shot("16-recorded-\(round)")
        }
        XCTAssert(press(app, ["Save to Photos"]), "Save")
        sleep(4)
        dump(app, "17-share")
        if !press(app, ["Save Video"], wait: 5) { _ = press(board, ["Save Video"], wait: 3) }
        sleep(3)
        _ = press(board, ["Allow", "OK", "Allow Full Access"], wait: 3)
        sleep(2)
        shot("18-saved")
    }
}
