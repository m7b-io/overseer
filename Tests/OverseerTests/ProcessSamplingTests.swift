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

  func testOnlyTranslatedProcessesUseTheNativeTickRate() {
    let intel = mach_timebase_info_data_t(numer: 1, denom: 1)
    let appleSilicon = mach_timebase_info_data_t(numer: 125, denom: 3)

    func busyCore(
      ticksPerSecond: UInt64, reported: mach_timebase_info_data_t, isTranslated: Bool, nativeTicksPerSecond: UInt64?
    ) -> Double {
      let timebase = ProcessSampler.cpuTimebase(
        reported: reported, isTranslated: isTranslated, nativeTicksPerSecond: nativeTicksPerSecond)
      return ProcessSampler.cpuPercent(ticks: ticksPerSecond, elapsedNS: 1_000_000_000, timebase: timebase)
    }

    let rosetta = busyCore(
      ticksPerSecond: 24_000_000, reported: intel, isTranslated: true, nativeTicksPerSecond: 24_000_000)
    XCTAssertEqual(rosetta, 100, accuracy: 0.0001)

    for unusableRate: UInt64? in [nil, 0] {
      let fallback = busyCore(
        ticksPerSecond: 24_000_000, reported: intel, isTranslated: true, nativeTicksPerSecond: unusableRate)
      XCTAssertEqual(fallback, 2.4, accuracy: 0.0001)
    }

    let nativeIntel = busyCore(
      ticksPerSecond: 1_000_000_000, reported: intel, isTranslated: false, nativeTicksPerSecond: 24_000_000)
    XCTAssertEqual(nativeIntel, 100, accuracy: 0.0001)

    let nativeAppleSilicon = busyCore(
      ticksPerSecond: 24_000_000, reported: appleSilicon, isTranslated: false, nativeTicksPerSecond: 1_000_000_000)
    XCTAssertEqual(nativeAppleSilicon, 100, accuracy: 0.0001)
  }

  func testReusedPIDStartsItsOwnCPUHistory() throws {
    let timebase = ProcessSampler.timebase
    var startSeconds: UInt64 = 0
    var cpuMS: UInt64 = 0
    var uptimeMS: UInt64 = 0

    let sampler = ProcessSampler(
      listPIDs: { [42] },
      readBSDInfo: { _ in
        var info = proc_bsdinfo()
        info.pbi_start_tvsec = startSeconds
        return info
      },
      readTaskInfo: { _ in
        var info = proc_taskinfo()
        info.pti_total_user = cpuMS * 1_000_000 * UInt64(timebase.denom) / UInt64(timebase.numer)
        return info
      },
      uptimeNS: { uptimeMS * 1_000_000 }
    )

    func cpuPercent(startedAt start: UInt64, usedMS: UInt64, atMS now: UInt64) throws -> Double {
      (startSeconds, cpuMS, uptimeMS) = (start, usedMS, now)
      return try XCTUnwrap(sampler.snapshot(includeCommandPath: false).first).cpuPercent
    }

    XCTAssertEqual(try cpuPercent(startedAt: 100, usedMS: 1_000, atMS: 1_000), 0)
    XCTAssertEqual(try cpuPercent(startedAt: 100, usedMS: 1_500, atMS: 2_000), 50, accuracy: 0.001)

    XCTAssertEqual(try cpuPercent(startedAt: 200, usedMS: 3_500, atMS: 3_000), 0)
    XCTAssertEqual(try cpuPercent(startedAt: 200, usedMS: 3_750, atMS: 4_000), 25, accuracy: 0.001)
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
