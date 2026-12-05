import XCTest
final class LaunchTests: XCTestCase {
    func testColdLaunchAndVehiclePage() {
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.navigationBars["九号出行"].waitForExistence(timeout: 15))
        let link = app.buttons["connectVehicle"]
        for _ in 0..<5 { if link.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5)); link.tap()
        XCTAssertTrue(app.navigationBars["连接车辆"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["scanVehicles"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.lifetime = .keepAlways; add(attachment)
        app.terminate(); app.launch()
        XCTAssertTrue(app.navigationBars["九号出行"].waitForExistence(timeout: 10))
    }
}
