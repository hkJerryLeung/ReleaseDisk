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

    func testReadsSlicedDataWithRecordLineEndingsAndAnUnterminatedFinalField() throws {
        let file = "/Volumes/Work SSD/鏡頭\r\n多語言 🎥.mov"
        let padded = Data((
            "paddingp20\0cColour\0u502\0\r\nf3\0ar\0n/Volumes/Work SSD/a\0" +
            "\r\np21\0cEditor\0u501\0\r\nf12\0aw\0n\(file)"
        ).utf8)
        let data = padded.dropFirst(7)
        let blockers = LsofParser().parse(data, volumes: [workVolume])
        XCTAssertEqual(blockers.map(\.pid), [20, 21])
        let editor = try XCTUnwrap(blockers.first { $0.pid == 21 })
        XCTAssertEqual(editor.userID, 501)
        XCTAssertEqual(editor.files, [
            BlockingFile(path: file, descriptor: "12", accessMode: .write)
        ])
        XCTAssertFalse(try XCTUnwrap(blockers.first { $0.pid == 20 }).isWriting)
    }

    func testSkipsEmptyAndUnrelatedFieldsAndResetsAtProcessBoundaries() throws {
        let parser = LsofParser()
        XCTAssertTrue(parser.parse(Data(), volumes: [workVolume]).isEmpty)
        let output = Data((
            "\0\0\n\0p17\0u501\0cApp\0R1\0fcwd\0aw\0n/Volumes/Work SSD\0\n" +
            "pinvalid\0cOther\0f8\0n/Volumes/Work SSD/ignored\0\n" +
            "p18\0f5\0xignored\0n/Volumes/Work SSD/Read me\0\n" +
            "f5\0n/Volumes/Work SSD/Read me\0\0"
        ).utf8)
        let blockers = parser.parse(output, volumes: [workVolume])
        XCTAssertEqual(blockers.count, 2)
        let first = try XCTUnwrap(blockers.first { $0.pid == 17 })
        XCTAssertEqual(first.paths, [workVolume.mountPath])
        XCTAssertTrue(first.hasWorkingDirectory)
        XCTAssertTrue(first.isWriting)
        let second = try XCTUnwrap(blockers.first { $0.pid == 18 })
        XCTAssertEqual(second.command, "PID 18")
        XCTAssertEqual(second.files, [
            BlockingFile(path: "/Volumes/Work SSD/Read me", descriptor: "5", accessMode: .unknown)
        ])
    }

    func testLargeScanPreservesEveryDescriptorAndOnlyIncludesTheSelectedDrive() throws {
        let count = 10_000
        var data = Data("p42\0cEditor\0u501\0\n".utf8)
        for i in 0..<count {
            data.append(contentsOf: "f\(i)\0ar\0n/Volumes/Work SSD/Clip \(i).mov\0\n".utf8)
            data.append(contentsOf: "f\(i + count)\0aw\0n/Volumes/Work SSD Archive/Clip \(i).mov\0\n".utf8)
        }
        let blockers = LsofParser().parse(data, volumes: [workVolume])
        XCTAssertEqual(blockers.count, 1)
        let editor = try XCTUnwrap(blockers.first)
        XCTAssertEqual(editor.files.count, count)
        XCTAssertEqual(Set(editor.files.map(\.descriptor)), Set((0..<count).map(String.init)))
        XCTAssertFalse(editor.isWriting)
        XCTAssertEqual(editor.volumeIDs, [workVolume.id])
    }

    func testNonconsecutivePIDGroupsMergeAcrossCanonicalAndNestedMountNames() throws {
        let media = MountedVolume(id: "cafe", name: "Café", mountPath: "/Volumes/Café",
                                  deviceIdentifier: "disk8", storageKind: .solidState, busProtocol: "USB",
                                  filesystem: "apfs", totalSize: nil)
        let child = MountedVolume(id: "sub", name: "字幕", mountPath: "/Volumes/Café/字幕",
                                  deviceIdentifier: "disk7", storageKind: .unknown, busProtocol: nil,
                                  filesystem: nil, totalSize: nil)
        let nested = "/Volumes/Cafe\u{301}/字幕/檔案"
        let output = Data((
            "p31\0cEditor\0u501\0\nf3\0ar\0n\(nested)\0\n" +
            "p32\0cOther\0u502\0\nf9\0arw\0n/Volumes/Work SSD/movie\0\n" +
            "p31\0f4\0au\0n/Volumes/Work SSD/clip\0\n" +
            "p31\0f3\0ar\0n\(nested)\0\n"
        ).utf8)
        let list = LsofParser().parse(output, volumes: [workVolume, media, child])
        XCTAssertEqual(list.map(\.pid), [31, 32])
        let editor = try XCTUnwrap(list.first)
        XCTAssertEqual(editor.command, "Editor")
        XCTAssertEqual(editor.userID, 501)
        XCTAssertEqual(editor.volumeIDs, [media.id, child.id, workVolume.id])
        XCTAssertEqual(editor.files.count, 2)
        XCTAssertEqual(editor.displayFile?.accessMode, .readWrite)
        XCTAssertEqual(list.last?.files.first?.accessMode, .unknown)
    }
}
