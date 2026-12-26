import XCTest

@testable import overseer

final class ConfigSecurityTests: XCTestCase {
  func testValidationRejectsAllProcessKillRule() {
    let config = singleRuleConfig(process: nil, metric: .memoryMB, threshold: 100, action: .kill, onlyTreeRoots: true)

    XCTAssertThrowsError(try config.validate())
  }

  func testValidationRejectsZeroThresholdKillRule() {
    let config = singleRuleConfig(process: "node", metric: .memoryMB, threshold: 0, action: .kill, onlyTreeRoots: true)

    XCTAssertThrowsError(try config.validate())
  }

  func testValidationRejectsPIDFileOnlyKillRule() {
    let config = singleRuleConfig(
      process: nil, pidFileGlob: "/tmp/*.pid", metric: .memoryMB, threshold: 100, action: .kill, onlyTreeRoots: true
    )

    XCTAssertThrowsError(try config.validate())
  }
}
