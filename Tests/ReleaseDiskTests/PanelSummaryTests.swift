import XCTest
@testable import ReleaseDisk

final class PanelSummaryTests: XCTestCase {
    private let volume = MountedVolume(
        id: "drive", name: "測試", mountPath: "/Volumes/測試", deviceIdentifier: "drive",
        storageKind: .unknown, busProtocol: nil, filesystem: nil, totalSize: nil
    )

    private func process(_ files: [BlockingFile], pid: Int32 = 50) -> BlockingProcess {
        BlockingProcess(pid: pid, command: "Finder", userID: 501, files: files,
                        volumeIDs: [volume.id], identity: nil)
    }

    private func file(_ mode: BlockingAccessMode, _ descriptor: String) -> BlockingFile {
        BlockingFile(path: "\(volume.mountPath)/影片\n\(descriptor).mov",
                     descriptor: descriptor, accessMode: mode)
    }

    func testDisplayPriorityAndReadOnlyStatusMatchTheOriginalHandles() {
        let handles = [file(.read, "3"), file(.read, "cwd"), file(.unknown, "cwd"),
                       file(.readWrite, "4"), file(.write, "5"), file(.unknown, "6")]
        let inputs: [[BlockingFile]] = [[]] + handles.map { [$0] }
            + handles.flatMap { a in handles.flatMap { b in handles.map { [a, b, $0] } } }
        let identity = ProcessIdentity(
            pid: 50, parentPID: 1, userID: 501, startSeconds: 3, startMicroseconds: 4,
            executablePath: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
            isSystemProcess: true
        )
        let policy = TerminationPolicy(currentUserID: 501, currentProcessID: 999)
        for files in inputs {
            let expected = files.first(where: { $0.accessMode.isWriting })
                ?? files.first(where: \.isWorkingDirectory)
                ?? files.first
            let initial = process(files)
            let verified = initial.withIdentity(identity)
            XCTAssertNil(initial.identity)
            XCTAssertEqual(verified.identity, identity)
            XCTAssertEqual(verified.files, files)
            XCTAssertEqual(verified.displayFile, expected)
            XCTAssertEqual(verified.isWriting, files.contains { $0.accessMode.isWriting })
            XCTAssertEqual(verified.hasWorkingDirectory, files.contains(where: \.isWorkingDirectory))
            let canRelease = !files.isEmpty && files.allSatisfy { $0.accessMode == .read }
            XCTAssertEqual(policy.eligibility(of: verified), canRelease ? .safeRelease : .allowed)
            XCTAssertEqual(policy.eligibility(of: initial), .protected(reason: .unknownIdentity))
        }
    }

    func testCountIsPerWritingProcessAndTheFirstWriterCanBeLastInALargeList() {
        var handles = Array(repeating: file(.read, "3"), count: 10_000)
        handles[0] = file(.read, "cwd")
        let reader = process(handles)
        let last = file(.readWrite, "10003")
        handles.append(last)
        let writer = process(handles, pid: 51)
        let another = process([file(.write, "8"), file(.write, "7")], pid: 52)
        XCTAssertEqual(reader.displayFile, handles.first)
        XCTAssertEqual(writer.displayFile, last)
        XCTAssertEqual(another.displayFile, another.files.first)
        let busy = VolumeInspection(volume: volume, blockers: [reader, writer, another])
        XCTAssertEqual(busy.writerCount, 2)
        XCTAssertTrue(DriveFilter.writing.includes(busy))
        let readOnly = VolumeInspection(volume: volume, blockers: [reader])
        XCTAssertEqual(readOnly.writerCount, 0)
        XCTAssertTrue(DriveFilter.busy.includes(readOnly))
        XCTAssertFalse(DriveFilter.writing.includes(readOnly))
        let idle = VolumeInspection(volume: volume, blockers: [])
        XCTAssertEqual(idle.writerCount, 0)
        XCTAssertFalse(DriveFilter.busy.includes(idle))
    }
}
