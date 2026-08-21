import XCTest

/// Deliberately minimal. The app talks to live Supabase on launch, so anything
/// beyond "it starts" would be asserting against Josue's real schedule.
final class LifeDashboardUITests: XCTestCase {
    func testLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertEqual(app.state, .runningForeground)
    }
}
