import Darwin
import XCTest

@testable import overseer

final class ProcessSamplingTests: XCTestCase {
  func testOneBusyCoreIs100PercentAcrossMachTimebases() {
    let timebases: [(mach_timebase_info_data_t, UInt64)] = [
      (.init(numer: 1, denom: 1), 1_000_000_000),
      (.init(numer: 125, denom: 3), 24_000_000),
    ]
    for (timebase, ticksPerSecond) in timebases {
      for seconds: UInt64 in [1, 5] {
        let elapsedNS = seconds * 1_000_000_000
        let busy = ProcessSampler.cpuPercent(ticks: seconds * ticksPerSecond, elapsedNS: elapsedNS, timebase: timebase)
        XCTAssertEqual(busy, 100, accuracy: 0.0001)
        XCTAssertEqual(ProcessSampler.cpuPercent(ticks: 0, elapsedNS: elapsedNS, timebase: timebase), 0)
      }
    }
  }

  func testExecutablePathCacheRetriesAfterFailedLookup() {
    var cache = ExecutablePathCache()
    let startTime = ProcessStartTime(seconds: 10, microseconds: 0)
    var attempts = 0

    let first = cache.resolve(pid: 42, startTime: startTime) { _ in
      attempts += 1
      return nil
    }
    XCTAssertNil(first)
    XCTAssertEqual(attempts, 1)

    let second = cache.resolve(pid: 42, startTime: startTime) { _ in
      attempts += 1
      return "/usr/local/bin/node"
    }
    XCTAssertEqual(second, "/usr/local/bin/node")
    XCTAssertEqual(attempts, 2)

    let third = cache.resolve(pid: 42, startTime: startTime) { _ in
      attempts += 1
      return "/usr/local/bin/other"
    }
    XCTAssertEqual(third, "/usr/local/bin/node")
    XCTAssertEqual(attempts, 2)
  }
}
