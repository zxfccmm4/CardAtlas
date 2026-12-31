import XCTest

/// Real tap-through smoke tests for the flows that deep links cannot verify
/// (grid tap -> detail, featured tap -> detail, detail modes, immersive, wander).
final class LaunchSmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-hasSeenOnboarding", "YES"] + extraArguments
        app.launch()
        return app
    }

    @discardableResult
    private func openFirstCard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let tile = app.buttons.matching(identifier: "cardTile").firstMatch
        guard tile.waitForExistence(timeout: 15) else {
            XCTFail("card tile not found", file: file, line: line)
            return false
        }
        tile.tap()
        let opened = app.buttons["展示"].waitForExistence(timeout: 6)
        XCTAssertTrue(opened, "tapping a grid card should open the detail screen", file: file, line: line)
        return opened
    }

    func testTapGridCardOpensDetail() {
        let app = launch(["-deeplink", "cardatlas://explore"])
        guard openFirstCard(app) else { return }
        XCTAssertTrue(app.staticTexts["百夫长黑卡"].exists)
        // Three views + effect menu are present on the detail screen.
        XCTAssertTrue(app.buttons["钱包"].exists)
        XCTAssertTrue(app.buttons["原尺寸"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "光效")).firstMatch.exists)
        // Bottom action bar (收藏 may read 已收藏 when this card is already favorited).
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "收藏")).firstMatch.exists)
        XCTAssertTrue(app.buttons["卡册"].exists)
        XCTAssertTrue(app.buttons["分享"].exists)
    }

    func testTapFeaturedCardOpensDetail() {
        let app = launch(["-deeplink", "cardatlas://discover"])
        let featured = app.buttons.matching(identifier: "featuredCard").firstMatch
        XCTAssertTrue(featured.waitForExistence(timeout: 15), "featured card not found")
        featured.tap()
        XCTAssertTrue(app.buttons["展示"].waitForExistence(timeout: 6), "tapping a featured card should open detail")
    }

    func testHomeStackOpensDetail() {
        let app = launch()
        let hero = app.buttons.matching(identifier: "homeHeroCard").firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 15), "home hero card not found")
        XCTAssertTrue(app.buttons.matching(identifier: "homeMenuButton").firstMatch.exists)

        let horizButton = app.buttons["homeAxisHorizontal"]
        let vertButton = app.buttons["homeAxisVertical"]
        XCTAssertTrue(horizButton.waitForExistence(timeout: 5), "horizontal toggle not found")
        XCTAssertTrue(vertButton.exists, "vertical toggle not found")

        // Verify live switching between vertical and horizontal modes.
        horizButton.tap()
        XCTAssertTrue(horizButton.isSelected, "horizontal mode should become selected after tap")
        XCTAssertTrue(app.buttons.matching(identifier: "homeHeroCard").firstMatch.waitForExistence(timeout: 4))

        vertButton.tap()
        XCTAssertTrue(vertButton.isSelected, "vertical mode should become selected after tap")
        XCTAssertTrue(app.buttons.matching(identifier: "homeHeroCard").firstMatch.waitForExistence(timeout: 4))

        app.buttons.matching(identifier: "homeHeroCard").firstMatch.tap()
        XCTAssertTrue(app.buttons["展示"].waitForExistence(timeout: 6), "tapping the home hero card should open detail")
    }

    func testDetailWalletAndOriginalModes() {
        let app = launch(["-deeplink", "cardatlas://explore"])
        guard openFirstCard(app) else { return }

        app.buttons["钱包"].tap()
        XCTAssertTrue(app.staticTexts["轻点卡面，试试刷卡"].waitForExistence(timeout: 4))
        let walletCard = app.buttons.matching(identifier: "walletCard").firstMatch
        XCTAssertTrue(walletCard.waitForExistence(timeout: 4))
        walletCard.tap()
        let simulateText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "靠近读卡器", "模拟刷卡完成")).firstMatch
        XCTAssertTrue(simulateText.waitForExistence(timeout: 5), "wallet tap should start the simulated payment")

        // Segmented control switches back to 展示 and the wallet caption disappears.
        app.buttons["展示"].tap()
        XCTAssertTrue(app.staticTexts["轻点卡面，试试刷卡"].waitForNonExistence(timeout: 4))

        app.buttons["原尺寸"].tap()
        XCTAssertTrue(app.staticTexts["1536 × 969 · 无光效"].waitForExistence(timeout: 6))
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(app.buttons["展示"].waitForExistence(timeout: 4))
    }

    func testTapStageCardOpensImmersive() {
        let app = launch(["-deeplink", "cardatlas://explore"])
        guard openFirstCard(app) else { return }
        let stageCard = app.buttons.matching(identifier: "detailStageCard").firstMatch
        XCTAssertTrue(stageCard.waitForExistence(timeout: 4))
        stageCard.tap()
        let hint = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "下滑退出")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "tapping the stage card should open immersive mode")
        app.buttons["关闭"].firstMatch.tap()
        XCTAssertTrue(app.buttons["展示"].waitForExistence(timeout: 4))
    }

    func testWanderOpensFromDiscover() {
        let app = launch(["-deeplink", "cardatlas://discover"])
        let shuffle = app.buttons["随机漫游"]
        XCTAssertTrue(shuffle.waitForExistence(timeout: 15), "wander button not found")
        shuffle.tap()
        XCTAssertTrue(app.staticTexts["左右滑动换一张 · 下滑退出 · 轻点隐藏信息"].waitForExistence(timeout: 5))
    }
}
