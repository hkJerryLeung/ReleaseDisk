import XCTest
@testable import ReleaseDisk

final class LsofParserTests: XCTestCase {
    private let workVolume = MountedVolume(
        id: "disk-test-work",
        name: "Work SSD",
        mountPath: "/Volumes/Work SSD",
        deviceIdentifier: "disk9s1",
        storageKind: .solidState,
        busProtocol: "USB",
        filesystem: "apfs",
        totalSize: 1_000_000
    )

    private let workArchiveVolume = MountedVolume(
        id: "disk-test-archive",
        name: "Work SSD Archive",
        mountPath: "/Volumes/Work SSD Archive",
        deviceIdentifier: "disk10s1",
        storageKind: .rotational,
        busProtocol: "USB",
        filesystem: "apfs",
        totalSize: 2_000_000
    )

    func testParsesNULTerminatedProcessAndFileFields() {
        let output = Data(
            (
                "p123\0R1\0cnode\0u501\0\n" +
                "fcwd\0a \0n/Volumes/Work SSD/My Project\0\n" +
                "f17\0aw\0n/Volumes/Work SSD/output.mov\0\n"
            ).utf8
        )

        let blockers = LsofParser().parse(output, volumes: [workVolume])

        XCTAssertEqual(blockers.count, 1)
        XCTAssertEqual(blockers[0].pid, 123)
        XCTAssertEqual(blockers[0].command, "node")
        XCTAssertEqual(blockers[0].userID, 501)
        XCTAssertEqual(blockers[0].files.count, 2)
        XCTAssertTrue(blockers[0].hasWorkingDirectory)
        XCTAssertTrue(blockers[0].isWriting)
        XCTAssertEqual(blockers[0].volumeIDs, [workVolume.id])
    }

    func testPreservesUnicodeSpacesAndEmbeddedNewlineInPath() {
        let unusualPath = "/Volumes/Work SSD/中文 folder/line\nbreak.mov"
        let output = Data(
            ("p77\0cComet\0u501\0\nf52\0ar\0n\(unusualPath)\0\n").utf8
        )

        let blockers = LsofParser().parse(output, volumes: [workVolume])

        XCTAssertEqual(blockers.first?.files.first?.path, unusualPath)
    }

    func testMountPathBoundaryDoesNotMatchLongerVolumeName() {
        let output = Data(
            (
                "p200\0ctool\0u501\0\n" +
                "f3\0ar\0n/Volumes/Work SSD Archive/file.dat\0\n"
            ).utf8
        )

        let blockers = LsofParser().parse(
            output,
            volumes: [workVolume, workArchiveVolume]
        )

        XCTAssertEqual(blockers.count, 1)
        XCTAssertEqual(blockers[0].volumeIDs, [workArchiveVolume.id])
    }

    func testIgnoresSocketsAndFilesOutsideSelectedVolumes() {
        let output = Data(
            (
                "p44\0cservice\0u501\0\n" +
                "f8\0ar\0n127.0.0.1:8080\0\n" +
                "f9\0ar\0n/Users/test/local.txt\0\n"
            ).utf8
        )

        XCTAssertTrue(
            LsofParser().parse(output, volumes: [workVolume]).isEmpty
        )
    }
}
