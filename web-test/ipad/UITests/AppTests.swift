import XCTest

/// Uses the real iPad app, installed beforehand, with real touches. The app writes what its page reports to /tmp/ipad/app.log.
final class AppTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "io.github.a-mirnejad.pdfboard")

    override class func setUp() { HomeScreenTests.setUp() }

    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/ipad/\(name).png"))
    }

    func last() -> String { ((try? String(contentsOfFile: "/tmp/ipad/app.log", encoding: .utf8)) ?? "").split(separator: "\n").last.map(String.init) ?? "" }

    func expect(_ name: String, _ part: String, wait: TimeInterval = 8) {
        let end = Date() + wait
        while Date() < end { if last().contains(part) { print("NOTE ok   " + name); return }; usleep(200_000) }
        print("NOTE BAD  " + name + " | " + last())
        XCTFail(name)
    }

    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    func click(_ start: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        if button.waitForExistence(timeout: 8) { button.tap() } else { print("NOTE BAD  no button " + start); XCTFail(start) }
    }

    /// Tools and options say whether they are pressed, so they are not plain buttons here.
    func choose(_ name: String) {
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        if item.waitForExistence(timeout: 8) { item.tap() } else { print("NOTE BAD  nothing called " + name); XCTFail(name) }
    }

    func testApp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        app.launchArguments = ["-report", "-open", "/tmp/ipad/t.pdf"]
        app.launch()
        expect("PDF opened from outside", "\"home\":false", wait: 120)
        expect("secure page with a microphone", "secure:true mic:true")
        expect("the page is drawn", "\"shown\":0", wait: 60); sleep(5) // a slow simulator shows it later than the page thinks
        shot("20-app")
        let right = at(0.7, 0.6), left = at(0.3, 0.6)
        at(0.95, 0.6).tap(); expect("tap: next page", "\"cur\":1")
        right.press(forDuration: 0.01, thenDragTo: at(0.3, 0.6), withVelocity: XCUIGestureVelocity(2500), thenHoldForDuration: 0); expect("swipe left: next page", "\"cur\":2")
        left.press(forDuration: 0.01, thenDragTo: at(0.7, 0.6), withVelocity: XCUIGestureVelocity(2500), thenHoldForDuration: 0); expect("swipe right: back", "\"cur\":1")
        choose("Eraser"); choose("Touched part"); expect("the second eraser is there", "\"tool\":\"er\""); shot("20b-eraser"); choose("Pen")
        click("Full screen"); expect("full screen", "class:full"); sleep(4); shot("21-full")
        at(0.5, 0.55).tap(); expect("tools over the page", "peek")
        click("Record"); expect("recording", "\"rec\":true", wait: 12); sleep(4); shot("22-recording")
        click("Stop"); expect("video made", "clip:", wait: 5); sleep(3); print("NOTE " + last()); shot("23-clip")
        click("Save to Photos"); expect("saved to Photos", "Done. The video", wait: 15); shot("24-saved")
        app.terminate()
        app.launchArguments = ["-report"]
        app.launch(); expect("starts again", "\"home\":true", wait: 20); sleep(3); shot("25-files")
        if !app.buttons.matching(NSPredicate(format: "label CONTAINS 'pages'")).firstMatch.waitForExistence(timeout: 5) { print("NOTE BAD  files kept"); XCTFail("files") } else { print("NOTE ok   files kept") }
    }
}
