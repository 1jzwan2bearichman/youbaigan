import XCTest

final class Smoke: XCTestCase {
    func testFirstRunAndPreview() throws {
        let app = XCUIApplication()
        app.launch()
        let salary = app.textFields["月薪"]
        guard salary.waitForExistence(timeout: 5) else {
            throw XCTSkip(
                "Run on a fresh simulator to exercise onboarding without modifying an existing budget.")
        }
        capture("setup")
        salary.tap()
        salary.typeText("17400")
        app.buttons["下一步"].tap()
        let cost = app.textFields["0"].firstMatch
        XCTAssertTrue(cost.waitForExistence(timeout: 4))
        cost.tap()
        cost.typeText("9300")
        app.buttons["下一步"].tap()
        app.buttons["开始烧吧"].tap()
        let add = app.buttons["记一笔"]
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        capture("home")
        if app.buttons["支出明细"].exists { app.buttons["支出明细"].tap() }
        capture("costs")
        add.tap()
        let amount = app.textFields["金额（元）"]
        XCTAssertTrue(amount.waitForExistence(timeout: 4))
        amount.tap()
        amount.typeText("35")
        XCTAssertTrue(app.staticTexts["又白干了 21 分钟"].waitForExistence(timeout: 3))
        capture("preview")
        let note = app.textFields["备注（选填）"]
        note.tap()
        note.typeText("Coffee")
        app.buttons["确认记入"].tap()
        let undo = app.buttons["已记入 · 撤销"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["−¥35.00"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Coffee"].exists)
        capture("expense")
        app.buttons["收入"].tap()
        amount.tap()
        amount.typeText("50")
        note.tap()
        note.typeText("Bonus")
        app.buttons["确认记入"].tap()
        XCTAssertTrue(app.staticTexts["+¥50.00"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Bonus"].exists)
        capture("income")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.staticTexts["+¥50.00"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["−¥35.00"].exists)
        XCTAssertTrue(app.staticTexts["Coffee"].exists)
        XCTAssertTrue(app.staticTexts["Bonus"].exists)
        capture("details")
        add.tap()
        app.buttons["删除这笔记录"].firstMatch.tap()
        XCTAssertFalse(app.staticTexts["+¥50.00"].exists)
        app.buttons["咖啡"].tap()
        app.buttons["确认记入"].tap()
        undo.tap()
        XCTAssertFalse(undo.exists)
        app.buttons["完成"].tap()
        app.buttons["盈亏日历"].tap()
        XCTAssertTrue(app.staticTexts["盈亏日历"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["day-1"].exists)
        XCTAssertFalse(app.buttons["月报"].exists)
        XCTAssertFalse(app.buttons["周报"].exists)
        app.switches["保存每日汇总到本机"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail-net"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["detail-payoff"].waitForExistence(timeout: 3))
        capture("calendar")
        app.buttons["完成"].tap()
        app.buttons["切换隐私模式"].tap()
        app.buttons["预算设置"].tap()
        XCTAssertTrue(app.buttons["临时查看设置"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.textFields["月薪"].exists)
    }
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
