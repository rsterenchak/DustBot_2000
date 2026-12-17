//
//  DustBotUITests.swift
//  DustBotUITests
//
//  Created by Robert Sterenchak on 12/17/26.
//

import XCTest

final class DustBotUITests: XCTestCase {

    override func setUpWithError() throws {
        // A UI test's later steps depend on its earlier ones, so stop at the first failure.
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunches() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // The app is on screen and running once launch returns.
        XCTAssertEqual(app.state, .runningForeground)
    }
}
