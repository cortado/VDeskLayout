import Foundation
import Testing
@testable import VDeskCore

@Suite struct WindowScanPolicyTests {
    let now = Date(timeIntervalSince1970: 10_000)

    @Test func scansNewProcess() {
        #expect(WindowScanPolicy.needsScan(lastScan: nil, windowCount: 3, trusted: true, now: now))
    }
    @Test func neverScansWithoutAccessibility() {
        #expect(!WindowScanPolicy.needsScan(lastScan: nil, windowCount: 3, trusted: false, now: now))
    }
    @Test func rescansWhenWindowCountGrows() {
        let last = WindowScanPolicy.Scan(windowCount: 2, found: 2, at: now)
        #expect(WindowScanPolicy.needsScan(lastScan: last, windowCount: 3, trusted: true, now: now))
    }
    @Test func usesCacheWhenNothingChanged() {
        let last = WindowScanPolicy.Scan(windowCount: 3, found: 2, at: now.addingTimeInterval(-60))
        #expect(!WindowScanPolicy.needsScan(lastScan: last, windowCount: 3, trusted: true, now: now))
    }
    @Test func rescansEmptyResultAfterAWhile() {
        // An empty scan (e.g. made before Accessibility was granted) must not stick forever.
        let last = WindowScanPolicy.Scan(windowCount: 3, found: 0, at: now.addingTimeInterval(-61))
        #expect(WindowScanPolicy.needsScan(lastScan: last, windowCount: 3, trusted: true, now: now))
    }
    @Test func rescansPeriodicallyAsSafetyNet() {
        let last = WindowScanPolicy.Scan(windowCount: 3, found: 2, at: now.addingTimeInterval(-601))
        #expect(WindowScanPolicy.needsScan(lastScan: last, windowCount: 3, trusted: true, now: now))
    }
}
