import Foundation
import XCTest
@testable import ReleaseDisk

final class LockScannerTests: XCTestCase {
    private let volume = MountedVolume(
        id: "disk1", name: "Studio", mountPath: "/Volumes/Studio", deviceIdentifier: "disk1",
        storageKind: .solidState, busProtocol: "USB", filesystem: "apfs", totalSize: nil
    )

    func testFocusedScanIntersectsProcessAndMountAndMergesTheWriters() throws {
        let second = MountedVolume(id: "disk2", name: "Studio 2", mountPath: "/Volumes/Studio 2",
                                   deviceIdentifier: "disk2", storageKind: .solidState, busProtocol: "USB",
                                   filesystem: "apfs", totalSize: nil)
        let pid = ProcessInfo.processInfo.processIdentifier
        let reader = LockScanner(runLsof: { arguments, timeout in
            let path = try XCTUnwrap(arguments.last)
            XCTAssertEqual(arguments, ["-nP", "-l", "-F0pcuRfan", "-a", "-p", String(pid), "+f", "--", path])
            XCTAssertGreaterThan(timeout, 0)
            XCTAssertLessThanOrEqual(timeout, 5)
            let access = path == second.mountPath ? "w" : "r"
            return Self.output("p\(pid)\0cEditor\0u501\0\nf5\0a\(access)\0n\(path)/A\0\n")
        })
        let items = try reader.scan(volumes: [volume, second], onlyPID: pid)
        XCTAssertEqual(items.count, 1)
        let blocker = try XCTUnwrap(items.first)
        XCTAssertEqual(blocker.pid, pid)
        XCTAssertEqual(blocker.volumeIDs, [volume.id, second.id])
        XCTAssertEqual(blocker.files.count, 2)
        XCTAssertTrue(blocker.isWriting)
        XCTAssertFalse(blocker.hasOnlyReadHandles)
        XCTAssertEqual(blocker.displayFile?.path, "/Volumes/Studio 2/A")
    }

    func testOnlyCleanNoMatchMeansNoHandles() throws {
        let none = LockScanner(runLsof: { _, _ in Self.output("", code: 1) })
        XCTAssertTrue(try none.scan(volumes: [volume], onlyPID: 44).isEmpty)
        let good = "p44\0cEditor\0u501\0\nf4\0ar\0n/Volumes/Studio/A\0\n"
        let bad = [
            Self.output("", code: 2),
            Self.output("", code: 1, error: "disk unavailable"),
            Self.output(good, code: 1),
            Self.output(good, error: "results may be incomplete"),
            Self.output(good, truncated: true),
            Self.output(""),
            Self.output("p45\0cEditor\0u501\0\nf4\0ar\0n/Volumes/Studio/A\0\n"),
            Self.output(good + "f8\0aw\0n/Volumes/Elsewhere/B\0\n"),
            Self.output(good + "f9\0aw\0"),
            Self.output(good + "f9\0aw\0n/Volumes/Studio/partial"),
            Self.output(good + "p45\0cOther\0u501\0\nf6\0aw\0n/Volumes/Studio/C\0\n")
        ]
        for (index, output) in bad.enumerated() {
            let reader = LockScanner(runLsof: { _, _ in output })
            XCTAssertThrowsError(try reader.scan(volumes: [volume], onlyPID: 44), "Invalid result \(index)")
        }
    }

    func testInvalidPIDDoesNotSelectEverything() {
        let reader = LockScanner(runLsof: { _, _ in
            XCTFail("An invalid process must not start a command")
            return Self.output("", code: 1)
        })
        for pid in [Int32(-2), 0, 1] {
            XCTAssertThrowsError(try reader.scan(volumes: [volume], onlyPID: pid))
        }
    }

    private static func output(_ text: String, code: Int32 = 0, error: String = "", truncated: Bool = false) -> CommandOutput {
        CommandOutput(standardOutput: Data(text.utf8), standardError: error, exitCode: code,
                      outputWasTruncated: truncated)
    }
}
