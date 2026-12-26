import Combine
import Foundation
import XCTest
@testable import ReleaseDisk

final class DriveMonitorTests: XCTestCase {
    @MainActor
    func testChangingDisksDropsThePreviewAndIgnoresOlderProgress() async throws {
        let requests = ScanRequests()
        let item = VolumeInspection(volume: testVolume, blockers: [])
        let old = AsyncStream<Void>.makeStream()
        let afterChange = AsyncStream<Void>.makeStream()
        defer {
            old.continuation.finish()
            afterChange.continuation.finish()
        }
        let monitor = DriveMonitor(scan: { previous, progress in
            if requests.record(previous) == 1 {
                await progress(item)
                for await _ in old.stream {}
                await progress(item)
                for await _ in afterChange.stream {}
                return InspectionSnapshot(volumes: [item], scannedAt: Date(), scanFailures: [])
            }
            return InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [])
        })
        try await waitUntil { monitor.panelSnapshot?.volumes == [item] }
        XCTAssertNil(monitor.snapshot)
        monitor.refresh(queueIfBusy: true)
        XCTAssertNil(monitor.panelSnapshot)
        old.continuation.finish()
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertNil(monitor.panelSnapshot)
        afterChange.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(monitor.panelSnapshot?.volumes, [])
        XCTAssertEqual(requests.values.count, 2)
    }

    @MainActor
    func testNewScanDoesNotDisplaceSettledCardsWithAPartialResult() async throws {
        let requests = ScanRequests()
        let original = VolumeInspection(volume: testVolume, blockers: [])
        var changed = testVolume
        changed.volumeUUID = "replacement"
        let next = VolumeInspection(volume: changed, blockers: [])
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let monitor = DriveMonitor(scan: { previous, progress in
            if requests.record(previous) == 1 {
                return InspectionSnapshot(volumes: [original], scannedAt: Date(), scanFailures: [])
            }
            await progress(next)
            for await _ in gate.stream {}
            return InspectionSnapshot(volumes: [next], scannedAt: Date(), scanFailures: [])
        })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        monitor.refresh()
        try await waitUntil { requests.values.count == 2 }
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(monitor.panelSnapshot?.volumes, [original])
        gate.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(monitor.panelSnapshot?.volumes, [next])
    }

    @MainActor
    func testEjectingAnEarlyCardCannotReviveItOrLeaveStaleSuccessOnRemount() async throws {
        let requests = ScanRequests()
        let volume = testVolume
        let item = VolumeInspection(volume: volume, blockers: [])
        let beforeEject = AsyncStream<Void>.makeStream()
        let remount = AsyncStream<Void>.makeStream()
        defer {
            beforeEject.continuation.finish()
            remount.continuation.finish()
        }
        let monitor = DriveMonitor(scan: { previous, progress in
            let number = requests.record(previous)
            switch number {
            case 1:
                await progress(item)
                for await _ in beforeEject.stream {}
            case 2:
                return InspectionSnapshot(volumes: [], scannedAt: Date(), scanFailures: [])
            default:
                await progress(item)
                for await _ in remount.stream {}
            }
            return InspectionSnapshot(volumes: [item], scannedAt: Date(), scanFailures: [])
        }, requestEject: { XCTAssertEqual($0, volume) })
        try await waitUntil { monitor.panelSnapshot?.volumes == [item] }
        XCTAssertEqual(monitor.displayName(for: volume), "Demo (disk99s1)")
        monitor.eject(volume)
        try await waitUntil { monitor.ejectingID == nil }
        XCTAssertNil(monitor.panelSnapshot)
        beforeEject.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(monitor.snapshot?.volumes, [])
        if case .ejected = monitor.status {} else { XCTFail("Missing confirmation") }
        monitor.refresh()
        try await waitUntil { monitor.panelSnapshot?.volumes == [item] }
        XCTAssertTrue(monitor.isScanning)
        XCTAssertNil(monitor.status)
        remount.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(monitor.snapshot?.volumes, [item])
        XCTAssertEqual(monitor.displayName(for: volume), "Demo")
    }

    @MainActor
    func testSupersededResultsAndErrorsCannotReplaceTheLastSnapshot() async throws {
        let volume = testVolume
        let old = VolumeInspection(volume: volume, blockers: [])
        for throwsError in [false, true] {
            let requests = ScanRequests()
            let stale = AsyncStream<Void>.makeStream()
            let fresh = AsyncStream<Void>.makeStream()
            defer {
                stale.continuation.finish()
                fresh.continuation.finish()
            }
            let monitor = DriveMonitor(scan: { previous, _ in
                let number = requests.record(previous)
                if number == 2 {
                    for await _ in stale.stream {}
                    if throwsError { throw POSIXError(.ENODEV) }
                }
                if number == 3 {
                    for await _ in fresh.stream {}
                }
                return InspectionSnapshot(volumes: number == 1 ? [old] : [],
                                          scannedAt: Date(timeIntervalSince1970: Double(number)), scanFailures: [])
            })
            try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
            monitor.refresh()
            try await waitUntil { requests.values.count == 2 }
            monitor.refresh(queueIfBusy: true)
            monitor.refresh(queueIfBusy: true)
            stale.continuation.finish()
            try await waitUntil { requests.values.count == 3 }
            XCTAssertEqual(monitor.snapshot?.volumes, [old])
            XCTAssertNil(monitor.presentedError)
            fresh.continuation.finish()
            try await waitUntil { !monitor.isScanning }
            XCTAssertEqual(monitor.snapshot?.volumes, [])
            XCTAssertEqual(requests.values.count, 3)
        }
    }

    @MainActor
    func testPreEjectScanCannotRestoreEjectedDriveOrClearSuccess() async throws {
        let volume = testVolume
        let old = VolumeInspection(volume: volume, blockers: [])
        let requests = ScanRequests()
        let stale = AsyncStream<Void>.makeStream()
        let fresh = AsyncStream<Void>.makeStream()
        defer {
            stale.continuation.finish()
            fresh.continuation.finish()
        }
        let monitor = DriveMonitor(scan: { previous, _ in
            let number = requests.record(previous)
            if number == 2 {
                for await _ in stale.stream {}
            }
            if number == 3 {
                for await _ in fresh.stream {}
            }
            return InspectionSnapshot(volumes: number < 3 ? [old] : [], scannedAt: Date(), scanFailures: [])
        }, requestEject: { XCTAssertEqual($0, volume) })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        monitor.refresh()
        try await waitUntil { requests.values.count == 2 }
        monitor.eject(volume)
        try await waitUntil { monitor.ejectingID == nil }
        stale.continuation.finish()
        try await waitUntil { requests.values.count == 3 }
        XCTAssertEqual(monitor.snapshot?.volumes, [])
        if case .ejected = monitor.status {} else { XCTFail("Success was cleared by the older scan") }
        fresh.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertEqual(requests.values.count, 3)
        if case .ejected = monitor.status {} else { XCTFail("Missing eject confirmation") }
    }

    @MainActor
    func testMountChangeDuringRetryStartsFreshWithoutPublishingTheRetry() async throws {
        let volume = testVolume
        let item = VolumeInspection(volume: volume, blockers: [])
        let failure = DriveScanFailure(mount: MountedDisk(path: "/Volumes/Slow", devicePath: "/dev/disk22"),
                                      cause: .command(.timedOut("lsof")))
        let requests = ScanRequests()
        let retry = AsyncStream<Void>.makeStream()
        let fresh = AsyncStream<Void>.makeStream()
        defer {
            retry.continuation.finish()
            fresh.continuation.finish()
        }
        let monitor = DriveMonitor(scan: { previous, _ in
            switch requests.record(previous) {
            case 1:
                return InspectionSnapshot(volumes: [item], scannedAt: Date(), scanFailures: [failure])
            case 2:
                for await _ in retry.stream {}
                throw POSIXError(.ENOENT)
            default:
                for await _ in fresh.stream {}
                return InspectionSnapshot(volumes: [item], scannedAt: Date(), scanFailures: [])
            }
        })
        try await waitUntil { requests.values.count == 2 }
        XCTAssertNotNil(monitor.presentedError)
        XCTAssertEqual(requests.values.last.flatMap { $0 }?.volumes, [item])
        monitor.refresh(queueIfBusy: true)
        retry.continuation.finish()
        try await waitUntil { requests.values.count == 3 }
        XCTAssertNil(requests.values.last.flatMap { $0 })
        XCTAssertNil(monitor.presentedError)
        XCTAssertEqual(monitor.snapshot?.volumes, [item])
        fresh.continuation.finish()
        try await waitUntil { !monitor.isScanning }
        XCTAssertTrue(monitor.snapshot?.scanFailures.isEmpty == true)
    }

    @MainActor
    func testDiskChangesDuringScanCoalesceIntoOneFollowUp() async throws {
        let requests = ScanRequests()
        let firstScanGate = AsyncStream<Void>.makeStream()
        defer { firstScanGate.continuation.finish() }

        let monitor = DriveMonitor(scan: { previous, _ in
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

        let monitor = DriveMonitor(scan: { previous, _ in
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
    func testEjectChecksTheLatestWriteWarningEvenIfTheCardWasReadOnly() async throws {
        let volume = testVolume
        let idle = VolumeInspection(volume: volume, blockers: [])
        let writer = BlockingProcess(
            pid: 34, command: "Editor", userID: 501,
            files: [BlockingFile(path: volume.mountPath + "/Film", descriptor: "5", accessMode: .write)],
            volumeIDs: [volume.id], identity: nil
        )
        let busy = VolumeInspection(volume: volume, blockers: [writer])
        let requests = ScanRequests()
        let monitor = DriveMonitor(scan: { previous, _ in
            let number = requests.record(previous)
            let items = number == 1 ? [idle] : (number == 2 ? [busy] : [])
            return InspectionSnapshot(volumes: items, scannedAt: Date(), scanFailures: [])
        }, requestEject: { XCTAssertEqual($0, volume) })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        let card = try XCTUnwrap(monitor.panelSnapshot?.volumes.first)
        XCTAssertEqual(card.writerCount, 0)
        monitor.refresh()
        try await waitUntil { !monitor.isScanning }
        var prompts = 0
        monitor.eject(card.volume) { prompts += 1; return false }
        XCTAssertEqual(prompts, 1)
        XCTAssertNil(monitor.ejectingID)
        XCTAssertNil(monitor.status)
        monitor.eject(card.volume) { prompts += 1; return true }
        try await waitUntil { monitor.ejectingID == nil && !monitor.isScanning }
        XCTAssertEqual(prompts, 2)
        XCTAssertEqual(requests.values.count, 3)
        if case .ejected = monitor.status {} else { XCTFail("Expected confirmed eject") }
    }

    @MainActor
    func testEjectDoesNotBlockPanelOrRepeatAndAlwaysRescans() async throws {
        let volume = testVolume
        for succeeds in [true, false] {
            let requests = ScanRequests()
            let gate = DispatchSemaphore(value: 0)
            defer { gate.signal() }
            let monitor = DriveMonitor(scan: { previous, _ in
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
            case (true, .ejected(let target)), (false, .ejectFailed(let target)):
                XCTAssertEqual(target.displayName, volume.name)
                XCTAssertEqual(target.volume, volume)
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
    func testFailedRescanDoesNotProveTheEjectSucceeded() async throws {
        let volume = testVolume
        let item = VolumeInspection(volume: volume, blockers: [])
        let mount = MountedDisk(path: volume.mountPath, devicePath: "/dev/\(volume.deviceIdentifier)")
        let failure = DriveScanFailure(mount: mount, cause: .command(.timedOut("lsof")))
        let requests = ScanRequests()
        let monitor = DriveMonitor(scan: { previous, _ in
            let first = requests.record(previous) == 1
            return InspectionSnapshot(volumes: first ? [item] : [], scannedAt: Date(),
                                      scanFailures: first ? [] : [failure])
        }, requestEject: { _ in throw POSIXError(.EBUSY) })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        monitor.eject(volume)
        try await waitUntil { monitor.ejectingID == nil && !monitor.isScanning }
        XCTAssertEqual(requests.values.count, 3)
        XCTAssertNotNil(monitor.presentedError)
        guard case .ejectFailed(let target) = monitor.status else { return XCTFail("Missing warning") }
        XCTAssertEqual(target.volume, volume)
    }

    @MainActor
    func testFailedEjectNamesTheExactDriveEvenIfItsDeviceIsReused() async throws {
        let first = testVolume
        let second = MountedVolume(id: "disk99s2", name: first.name, mountPath: "/Volumes/Demo 1",
                                   deviceIdentifier: "disk99s2", storageKind: .solidState, busProtocol: "USB",
                                   filesystem: "apfs", totalSize: nil, volumeUUID: "second")
        var changed = second
        changed.volumeUUID = "replacement"
        let replacement = changed
        let requests = ScanRequests()
        let monitor = DriveMonitor(scan: { previous, _ in
            let next = requests.record(previous) == 1 ? second : replacement
            let items = [first, next].map { VolumeInspection(volume: $0, blockers: []) }
            return InspectionSnapshot(volumes: items, scannedAt: Date(), scanFailures: [])
        }, requestEject: { target in
            XCTAssertEqual(target, second)
            throw POSIXError(.EBUSY)
        })
        try await waitUntil { monitor.snapshot != nil && !monitor.isScanning }
        XCTAssertEqual(monitor.snapshot?.displayName(for: first), "Demo (disk99s1)")
        let original = try XCTUnwrap(monitor.snapshot?.volumes.last)
        var failure: EjectTarget?
        let observation = monitor.$status.sink {
            if case .ejectFailed(let target) = $0 { failure = target }
        }
        defer { observation.cancel() }
        monitor.eject(second)
        try await waitUntil { monitor.ejectingID == nil && !monitor.isScanning }
        let target = try XCTUnwrap(failure)
        XCTAssertEqual(target.displayName, "Demo (disk99s2)")
        XCTAssertEqual(target.volume, second)
        XCTAssertTrue(original.scope.matches(target.volume))
        let current = try XCTUnwrap(monitor.snapshot)
        XCTAssertEqual(current.volumes.last?.volume, replacement)
        XCTAssertFalse(current.volumes.contains { $0.scope.matches(target.volume) })
        XCTAssertNil(monitor.status, "The old failure does not describe the replacement drive")
    }

    @MainActor
    func testReusedDeviceRequiresTheSameVolumeUUID() async throws {
        let volume = testVolume
        var changed = volume
        changed.volumeUUID = "replacement"
        XCTAssertFalse(VolumeScope(volume: volume).matches(changed))
        let monitor = DriveMonitor(scan: { _, _ in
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
        let monitor = DriveMonitor(scan: { previous, _ in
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
