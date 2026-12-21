import XCTest
final class C8Tests: XCTestCase {
    func testLanguages() throws {
        let app = XCUIApplication(bundleIdentifier:"com.yourname.LightMeter")
        for en in [true,false] {
            app.launchArguments = ["-AppleLanguages",en ? "(en)" : "(zh-Hans)","-AppleLocale",en ? "en_US" : "zh_CN","-meter.savePhoto","YES","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryXXXL"]
            app.launch()
            func tap(_ name:String) {
                let button = app.buttons[name].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout:4), name)
                button.tap()
            }
            tap(en ? "Meter" : "测光")
            tap(en ? "Spot metering" : "单点测光")
            XCTAssertTrue(app.buttons[en ? "Zone metering" : "分区测光"].isHittable)
            tap(en ? "Multi-spot metering" : "多点测光")
            tap(en ? "Zone metering" : "分区测光")
            tap(en ? "Range" : "测距")
            XCTAssertTrue(app.buttons[en ? "Lock distance" : "锁定测距"].exists)
            tap(en ? "Meter" : "测光")
            tap(en ? "Spot metering" : "单点测光")
            tap(en ? "Film & Gear" : "胶卷与器材")
            XCTAssertTrue(app.switches[en ? "Meter & Capture" : "测光并拍照"].waitForExistence(timeout: 3))
            try XCTUnwrap(app.buttons.matching(identifier: en ? "Readings" : "测光记录").allElementsBoundByIndex.last).tap()
            XCTAssertTrue(app.navigationBars[en ? "Readings" : "测光记录"].waitForExistence(timeout: 3))
            app.navigationBars.buttons.firstMatch.tap()
            app.swipeUp()
            let coffee = en ? "Buy Me a Coffee" : "请我喝杯咖啡"
            for _ in 0..<3 where !app.buttons[coffee].exists || !app.buttons[coffee].isHittable { app.swipeUp() }
            tap(coffee)
            XCTAssertTrue(app.navigationBars[coffee].waitForExistence(timeout:3))
            app.terminate()
        }
    }
}
