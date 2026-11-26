import Foundation
import XCTest
@testable import ReleaseDisk

final class DriveMonitorTests: XCTestCase {
    @MainActor
    func testDiskChangesDuringScanCoalesceIntoOneFollowUp() async throws {
        let requests = ScanRequests()
        let firstScanGate = DispatchSemaphore(value: 0)
        defer { firstScanGate.signal() }

        let monitor = DriveMonitor { previous in
            if requests.record(previous) == 1 {
                guard firstScanGate.wait(timeout: .now() + 3) == .success else {
                    throw CommandRunnerError.timedOut("diskutil")
                }
            }
            return InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [])
        }

        try await waitUntil { requests.values.count == 1 }
        for _ in 0..<3 {
            monitor.refresh(queueIfBusy: true)
        }
        firstScanGate.signal()

        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        XCTAssertEqual(requests.values.count, 2)
        XCTAssertTrue(requests.values.allSatisfy { $0 == nil })
        XCTAssertNil(monitor.presentedError)
    }

    @MainActor
    func testUnresponsiveDriveGetsOneRetryAndThenStops() async throws {
        let requests = ScanRequests()
        let failedMount = MountedDisk(path: "/Volumes/Test SSD", devicePath: "/dev/disk99s1")
        let failure = DriveScanFailure(mount: failedMount, cause: .command(.timedOut("lsof")))
        let partialSnapshot = InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [failure])

        let monitor = DriveMonitor { previous in
            requests.record(previous)
            return partialSnapshot
        }

        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        try await Task.sleep(for: .milliseconds(500))

        let scans = requests.values
        XCTAssertEqual(scans.count, 2)
        XCTAssertNil(scans.first.flatMap { $0 })
        XCTAssertEqual(scans.last.flatMap { $0 }?.scanFailures.first?.mount.path, failedMount.path)
        XCTAssertNotNil(monitor.presentedError)
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "The drive scan did not reach the expected state.")
    }
}

private final class ScanRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [InspectionSnapshot?] = []

    var values: [InspectionSnapshot?] {
        lock.withLock { snapshots }
    }

    @discardableResult
    func record(_ previous: InspectionSnapshot?) -> Int {
        lock.withLock {
            snapshots.append(previous)
            return snapshots.count
        }
    }
}
