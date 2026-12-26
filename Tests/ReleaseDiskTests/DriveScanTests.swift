import Foundation
import XCTest
@testable import ReleaseDisk

final class DriveScanTests: XCTestCase {
    @MainActor
    func testReadyDrivesReachTheEmptyPanelWhileTheMenuWaitsForTheWholeScan() async throws {
        let fixtures = (1...3).map { Self.volume($0) }
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        let source = DriveScan(describe: { mount in
            fixtures.first { $0.mountPath == mount.path }
        }, readBlockers: { volume in
            if volume == fixtures[2] { for await _ in gate.stream {} }
            return [Self.blocker(volume, pid: 55)]
        })
        let monitor = DriveMonitor(scan: { previous, progress in
            await source.inspect(fixtures.map(Self.mount), retrying: previous, onVolume: progress)
        })
        let deadline = ContinuousClock.now + .seconds(2)
        while monitor.panelSnapshot?.volumes.count != 2 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(monitor.panelSnapshot?.volumes.map(\.volume), Array(fixtures.prefix(2)))
        XCTAssertTrue(monitor.isScanning)
        XCTAssertNil(monitor.snapshot)
        XCTAssertEqual(monitor.totalBlockerCount, 0)
        XCTAssertNil(monitor.presentedError)
        gate.continuation.finish()
        let end = ContinuousClock.now + .seconds(2)
        while monitor.isScanning && ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(monitor.isScanning)
        XCTAssertEqual(monitor.snapshot?.volumes.map(\.volume), fixtures)
        XCTAssertEqual(monitor.panelSnapshot?.volumes.map(\.volume), fixtures)
        XCTAssertEqual(monitor.totalBlockerCount, 1)
    }

    func testRetryRechecksDescriptionsAndOnlyReusesKnownUnchangedDrives() async throws {
        let stable = Self.volume(1)
        let switched = Self.volume(2)
        var newMedia = switched
        newMedia.volumeUUID = "new-media"
        let replacement = newMedia
        var missingUUID = Self.volume(3)
        missingUUID.volumeUUID = nil
        var emptyUUID = Self.volume(4)
        emptyUUID.volumeUUID = ""
        let removed = Self.volume(5)
        let ignored = Self.volume(6)
        let unavailable = Self.volume(7)
        let failed = Self.volume(8)
        let added = Self.volume(9)
        let initial = [stable, switched, missingUUID, emptyUUID, removed, ignored, unavailable]
        let previous = InspectionSnapshot(
            volumes: initial.map { VolumeInspection(volume: $0, blockers: [Self.blocker($0, pid: 55)]) },
            scannedAt: Date(), scanFailures: [DriveScanFailure(mount: Self.mount(failed), cause: .generic("busy"))]
        )
        let mounted = [stable, replacement, missingUUID, emptyUUID, ignored, unavailable, failed, added]
        let reads = ScanLog()
        let scan = DriveScan(describe: { mount in
            if mount.path == ignored.mountPath { return nil }
            if mount.path == unavailable.mountPath { throw POSIXError(.ENODEV) }
            return mounted.first { $0.mountPath == mount.path }
        }, readBlockers: { volume in
            await reads.record(volume)
            return [Self.blocker(volume, pid: 66)]
        })
        let result = await scan.inspect(mounted.map(Self.mount), retrying: previous)
        let volumes = result.volumes.map(\.volume)
        XCTAssertEqual(volumes, [stable, replacement, missingUUID, emptyUUID, failed, added])
        XCTAssertEqual(result.volumes.compactMap { $0.blockers.first?.pid }, [55, 66, 66, 66, 66, 66])
        XCTAssertEqual(result.scanFailures.map(\.mount.path), [unavailable.mountPath])
        let readIDs = await reads.deviceIDs
        XCTAssertEqual(readIDs.sorted(), [replacement, missingUUID, emptyUUID, failed, added].map(\.id).sorted())
    }

    func testSameNameOrderIsIndependentOfCompletionAndReadFailuresStayVisible() async throws {
        let fixtures = (1...8).map { Self.volume($0) }
        let reads = ScanLog()
        let scan = DriveScan(describe: { mount in
            fixtures.first { $0.mountPath == mount.path }
        }, readBlockers: { volume in
            try await reads.start(volume)
            if volume == fixtures[1] || volume == fixtures[6] { throw CommandRunnerError.timedOut("lsof") }
            return []
        })
        let result = await scan.inspect(fixtures.reversed().map(Self.mount))
        let peak = await reads.peak
        let readIDs = await reads.deviceIDs
        XCTAssertEqual(peak, 3)
        XCTAssertEqual(readIDs.sorted(), fixtures.map(\.id).sorted())
        XCTAssertEqual(result.volumes.map(\.id), [1, 3, 4, 5, 6, 8].map { Self.volume($0).id })
        XCTAssertEqual(result.scanFailures.map(\.mount.path), [fixtures[1].mountPath, fixtures[6].mountPath])
    }

    private static func volume(_ number: Int) -> MountedVolume {
        let id = "disk\(number)s1"
        return MountedVolume(id: id, name: "Studio", mountPath: "/Volumes/Studio \(number)",
                             deviceIdentifier: id, storageKind: .solidState, busProtocol: "USB",
                             filesystem: "apfs", totalSize: nil, volumeUUID: "id-\(number)")
    }

    private static func mount(_ volume: MountedVolume) -> MountedDisk {
        MountedDisk(path: volume.mountPath, devicePath: "/dev/\(volume.deviceIdentifier)")
    }

    private static func blocker(_ volume: MountedVolume, pid: Int32) -> BlockingProcess {
        BlockingProcess(pid: pid, command: "Reader", userID: 501,
                        files: [BlockingFile(path: volume.mountPath, descriptor: "cwd", accessMode: .read)],
                        volumeIDs: [volume.id], identity: nil)
    }
}

private actor ScanLog {
    private(set) var deviceIDs: [String] = []
    private(set) var peak = 0
    private var active = 0

    func record(_ volume: MountedVolume) {
        deviceIDs.append(volume.id)
    }

    func start(_ volume: MountedVolume) async throws {
        active += 1
        defer { active -= 1 }
        peak = max(peak, active)
        record(volume)
        try await Task.sleep(for: .milliseconds(20))
    }
}
