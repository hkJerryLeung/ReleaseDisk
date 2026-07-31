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
        let mountPath = "/Volumes/WWT01"
        let projectPath = mountPath + "/04. App/12. ReleaseDisk"

        guard FileManager.default.fileExists(atPath: projectPath) else {
            throw XCTSkip("WWT01 測試磁碟目前未掛載")
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        child.currentDirectoryURL = URL(fileURLWithPath: projectPath)
        try child.run()

        defer {
            if child.isRunning {
                child.terminate()
                child.waitUntilExit()
            }
        }

        Thread.sleep(forTimeInterval: 0.2)

        let volume = MountedVolume(
            id: "integration-wwt01",
            name: "WWT01",
            mountPath: mountPath,
            deviceIdentifier: "integration-wwt01",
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

        let outcomes = ProcessTerminator().terminate(
            targets: [target],
            verifiedCurrentBlockers: currentBlockers,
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
