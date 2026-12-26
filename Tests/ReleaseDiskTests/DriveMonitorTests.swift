import Foundation
import XCTest
@testable import ReleaseDisk

final class DriveMonitorTests: XCTestCase {
    @MainActor
    func testDiskChangesDuringScanCoalesceIntoOneFollowUp() async throws {
        let requests = ScanRequests()
        let firstScanGate = AsyncStream<Void>.makeStream()
        defer { firstScanGate.continuation.finish() }

        let monitor = DriveMonitor(scan: { previous in
            if requests.record(previous) == 1 {
                for await _ in firstScanGate.stream {}
            }
            return InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [])
        })

        try await waitUntil { requests.values.count == 1 }
        for _ in 0..<3 {
            monitor.refresh(queueIfBusy: true)
        }
        firstScanGate.continuation.finish()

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

        let monitor = DriveMonitor(scan: { previous in
            requests.record(previous)
            return partialSnapshot
        })

        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        try await Task.sleep(for: .milliseconds(500))

        let scans = requests.values
        XCTAssertEqual(scans.count, 2)
        XCTAssertNil(scans.first.flatMap { $0 })
        XCTAssertEqual(scans.last.flatMap { $0 }?.scanFailures.first?.mount.path, failedMount.path)
        XCTAssertNotNil(monitor.presentedError)
    }

    @MainActor
    func testEjectDoesNotBlockPanelOrRepeatAndAlwaysRescans() async throws {
        let volume = testVolume
        for succeeds in [true, false] {
            let requests = ScanRequests()
            let gate = DispatchSemaphore(value: 0)
            defer { gate.signal() }
            let monitor = DriveMonitor(scan: { previous in
                let count = requests.record(previous)
                let item = VolumeInspection(volume: volume, blockers: [])
                return InspectionSnapshot(volumes: count == 2 && succeeds ? [] : [item],
                                          scannedAt: Date(), scanFailures: [])
            }, requestEject: { target in
                XCTAssertEqual(target, volume)
                XCTAssertFalse(Thread.isMainThread)
                guard gate.wait(timeout: .now() + 2) == .success, succeeds else {
                    throw POSIXError(.EBUSY)
                }
            })

            try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
            monitor.eject(volume)
            monitor.eject(volume)
            monitor.refresh(queueIfBusy: true)
            XCTAssertEqual(monitor.ejectingID, volume.id)
            gate.signal()
            try await waitUntil { monitor.ejectingID == nil && !monitor.isScanning }
            XCTAssertEqual(requests.values.count, 2)
            XCTAssertEqual(monitor.snapshot?.volumes.isEmpty, succeeds)
            switch (succeeds, monitor.status) {
            case (true, .ejected(let name)), (false, .ejectFailed(let name)):
                XCTAssertEqual(name, volume.name)
            default:
                XCTFail("Wrong eject outcome")
            }
            if succeeds {
                monitor.refresh()
                try await waitUntil { !monitor.isScanning }
                XCTAssertNil(monitor.status, "Reconnecting a drive must clear the previous ejection notice")
            }
        }
    }

    @MainActor
    func testReusedDeviceRequiresTheSameVolumeUUID() async throws {
        let volume = testVolume
        var changed = volume
        changed.volumeUUID = "replacement"
        XCTAssertFalse(TerminationScope(volume: volume).matches(changed))
        let monitor = DriveMonitor(scan: { _ in
            InspectionSnapshot(volumes: [VolumeInspection(volume: volume, blockers: [])],
                               scannedAt: Date(), scanFailures: [])
        }, requestEject: { _ in XCTFail("Stale volume was ejected") })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        monitor.eject(changed)
        XCTAssertNil(monitor.ejectingID)
    }

    @MainActor
    func testMenuCountDeduplicatesProcessesAcrossDrivesAndResetsAfterRescan() async throws {
        let first = testVolume
        let second = MountedVolume(id: "disk99s2", name: "Media", mountPath: "/Volumes/Media",
                                   deviceIdentifier: "disk99s2", storageKind: .solidState, busProtocol: "USB",
                                   filesystem: "apfs", totalSize: nil)
        let processes = LsofParser().parse(Data((
            "p41\0cEditor\0u501\0\nf3\0ar\0n/Volumes/Demo/one\0\n" +
            "f4\0aw\0n/Volumes/Media/two\0\n" +
            "p42\0cEditor\0u501\0\nf5\0ar\0n/Volumes/Media/other\0\n"
        ).utf8), volumes: [first, second])
        let inspections = [first, second].map { drive in
            VolumeInspection(volume: drive, blockers: processes.filter { $0.blocks(volume: drive) })
        }
        XCTAssertEqual(inspections.map { $0.blockers.count }, [1, 2])
        let requests = ScanRequests()
        let monitor = DriveMonitor(scan: { previous in
            let volumes = requests.record(previous) == 1 ? inspections : []
            return InspectionSnapshot(volumes: volumes, scannedAt: Date(), scanFailures: [])
        })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        XCTAssertEqual(monitor.totalBlockerCount, 2)
        monitor.refresh()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(monitor.totalBlockerCount, 0)
    }

    private var testVolume: MountedVolume {
        MountedVolume(id: "disk99s1", name: "Demo", mountPath: "/Volumes/Demo",
                      deviceIdentifier: "disk99s1", storageKind: .solidState, busProtocol: "USB",
                      filesystem: "apfs", totalSize: nil, volumeUUID: "original")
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
