import Darwin
import Foundation
import XCTest
@testable import ReleaseDisk

final class LiveLockIntegrationTests: XCTestCase {
    func testFindsAndTerminatesOwnedWorkingDirectoryBlocker() throws {
        try runTerminationTest(mode: .normal)
    }

    func testFindsAndForceTerminatesOwnedWorkingDirectoryBlocker() throws {
        try runTerminationTest(mode: .force)
    }

    private func runTerminationTest(
        mode: ProcessTerminationMode
    ) throws {
        guard let path = ProcessInfo.processInfo.environment["RELEASEDISK_TEST_VOLUME"] else {
            throw XCTSkip("Set RELEASEDISK_TEST_VOLUME to a mounted test volume under /Volumes.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
        let root = try directory.resourceValues(forKeys: [.volumeURLKey]).volume
        guard directory.deletingLastPathComponent().path == "/Volumes",
              root?.resolvingSymlinksInPath().path == directory.path else {
            XCTFail("RELEASEDISK_TEST_VOLUME must be the root of a mounted test volume.")
            return
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        child.currentDirectoryURL = directory
        try child.run()

        defer {
            if child.isRunning {
                child.terminate()
                child.waitUntilExit()
            }
        }

        Thread.sleep(forTimeInterval: 0.2)

        let volume = MountedVolume(
            id: "integration-fixture",
            name: directory.lastPathComponent,
            mountPath: directory.path,
            deviceIdentifier: "integration-fixture",
            storageKind: .solidState,
            busProtocol: "USB",
            filesystem: "apfs",
            totalSize: nil
        )

        let currentBlockers = try LockScanner().scan(volumes: [volume])
        guard let target = currentBlockers.first(
            where: { $0.pid == child.processIdentifier }
        ) else {
            XCTFail("lsof 未有偵測到測試 sleep 程序")
            return
        }

        XCTAssertTrue(target.hasWorkingDirectory)

        let focused = try LockScanner().scan(volumes: [volume], onlyPID: child.processIdentifier)
        XCTAssertEqual(focused, [target])

        let outcomes = ProcessTerminator().terminate(
            targets: [target],
            verifiedCurrentBlockers: focused,
            mode: mode,
            requiredVolumeID: volume.id
        )

        XCTAssertEqual(outcomes.count, 1)
        XCTAssertTrue(
            outcomes[0].succeeded,
            String(describing: outcomes[0].message)
        )

        let deadline = Date().addingTimeInterval(2)
        while child.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        XCTAssertFalse(child.isRunning)

        if mode == .force {
            child.waitUntilExit()
            XCTAssertEqual(child.terminationReason, .uncaughtSignal)
            XCTAssertEqual(child.terminationStatus, SIGKILL)
            XCTAssertEqual(outcomes[0].message, .signalSent(.force))
        }
    }
}
