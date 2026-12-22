import AppIntents
import XCTest
@testable import HealthView

final class EffortIntentTests: XCTestCase {
  func testPrivacy() {
    XCTAssertEqual(ReviewWorkoutsIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
    XCTAssertTrue(ReviewWorkoutsIntent.openAppWhenRun)
    XCTAssertThrowsError(try ReviewWorkoutsIntent.requireOptIn(false))
    XCTAssertNoThrow(try ReviewWorkoutsIntent.requireOptIn(true))
  }
}
