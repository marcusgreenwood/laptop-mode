import XCTest
@testable import TailRemote

final class ServiceStatusCacheTests: XCTestCase {
    @MainActor
    func testSlowServiceDoesNotBlockHostOrQueueRepeatedReads() async {
        let release = DispatchSemaphore(value: 0)
        let started = expectation(description: "single service read")
        started.assertForOverFulfill = true
        let updated = expectation(description: "snapshot refreshed")
        let cache = ServiceStatusCache {
            XCTAssertFalse(Thread.isMainThread)
            started.fulfill()
            _ = release.wait(timeout: .now() + 3)
            return .init(launchAtLogin: true, lockScreenAccess: true)
        }
        cache.current { _ in updated.fulfill() }
        await fulfillment(of: [started], timeout: 1)
        for _ in 0..<100 { XCTAssertFalse(cache.current().launchAtLogin) }
        release.signal()
        await fulfillment(of: [updated], timeout: 1)
        XCTAssertTrue(cache.current().launchAtLogin)
        XCTAssertTrue(cache.current().lockScreenAccess)
    }
}
