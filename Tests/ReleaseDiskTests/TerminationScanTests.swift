import Darwin
import XCTest
@testable import ReleaseDisk

final class TerminationScanTests: XCTestCase {
    private let first = MountedVolume(id: "disk1", name: "Source", mountPath: "/Volumes/Source",
                                      deviceIdentifier: "disk1", storageKind: .solidState, busProtocol: "USB",
                                      filesystem: "apfs", totalSize: nil, volumeUUID: "source")
    private let second = MountedVolume(id: "disk2", name: "Target", mountPath: "/Volumes/Target",
                                       deviceIdentifier: "disk2", storageKind: .solidState, busProtocol: "USB",
                                       filesystem: "apfs", totalSize: nil, volumeUUID: "target")
    private let finder = ProcessIdentity(
        pid: 100, parentPID: 1, userID: 501, startSeconds: 987, startMicroseconds: 1,
        executablePath: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", isSystemProcess: true
    )

    private var mounts: [MountedDisk] {
        [first, second].map { MountedDisk(path: $0.mountPath, devicePath: "/dev/\($0.deviceIdentifier)") }
    }

    private func blockers(_ volumes: [MountedVolume], otherMode: String) -> [BlockingProcess] {
        let fields = "p100\0cFinder\0u501\0\nf3\0ar\0n/Volumes/Source/input\0\n" +
            "f4\0a\(otherMode)\0n/Volumes/Target/output\0\n"
        return LsofParser().parse(Data(fields.utf8), volumes: volumes).map { $0.withIdentity(finder) }
    }

    func testSafeReleaseChecksFinderOnOtherDrivesAndKeepsTheSelectedScope() throws {
        for mode in ["r", "w", "u", "?"] {
            let scan = TerminationScan(mountedDisks: { self.mounts }, describe: { mount in
                mount.path == self.first.mountPath ? self.first : self.second
            }, readBlockers: { volumes in self.blockers(volumes, otherMode: mode) })
            let current = try scan.blockers(for: .safeRelease, scope: VolumeScope(volume: first))
            let identity = finder
            let canRelease = mode == "r"
            let terminator = ProcessTerminator(
                policy: TerminationPolicy(currentUserID: 501, currentProcessID: 99),
                identityProvider: { _ in identity },
                signalSender: { pid, signal in
                    XCTAssertTrue(canRelease, "Finder has a non-read handle on another drive")
                    XCTAssertEqual(pid, identity.pid)
                    XCTAssertEqual(signal, SIGTERM)
                    return 0
                }
            )
            let original = blockers([first], otherMode: mode)
            let results = terminator.terminate(targets: original, verifiedCurrentBlockers: current,
                                               mode: .safeRelease, requiredVolumeID: first.id)
            XCTAssertEqual(results.map(\.succeeded), [canRelease])
            XCTAssertEqual(results.map(\.message), [canRelease ? .signalSent(.safeRelease) : .finderNotReadOnly])
            XCTAssertEqual(current.first?.volumeIDs, [first.id, second.id])
            let moved = blockers([second], otherMode: mode)
            let missing = terminator.terminate(targets: original, verifiedCurrentBlockers: moved,
                                              mode: .safeRelease, requiredVolumeID: first.id)
            XCTAssertEqual(missing.map(\.message), [.noLongerBlocking])
        }
    }

    func testUnknownSecondDriveBlocksOnlySafeRelease() throws {
        let scan = TerminationScan(mountedDisks: { self.mounts }, describe: { mount in
            guard mount.path == self.first.mountPath else { throw POSIXError(.ENODEV) }
            return self.first
        }, readBlockers: { self.blockers($0, otherMode: "w") })
        let scope = VolumeScope(volume: first)
        XCTAssertThrowsError(try scan.blockers(for: .safeRelease, scope: scope))
        for mode in [ProcessTerminationMode.normal, .force] {
            let items = try scan.blockers(for: mode, scope: scope)
            XCTAssertEqual(items.first?.volumeIDs, [first.id])
        }
    }

    func testSwappedMediaDuringLockCheckInvalidatesThePreflight() throws {
        for mode in [ProcessTerminationMode.normal, .force, .safeRelease] {
            var swapped = false
            let scan = TerminationScan(mountedDisks: { self.mounts }, describe: { mount in
                var drive = mount.path == self.first.mountPath ? self.first : self.second
                if swapped { drive.volumeUUID = "new-media" }
                return drive
            }, readBlockers: { volumes in
                swapped = true
                return self.blockers(volumes, otherMode: "r")
            })
            XCTAssertThrowsError(try scan.blockers(for: mode, scope: VolumeScope(volume: first)))
        }
    }

    func testMissingSelectedDriveDoesNotSignalABlockerOnAnotherDrive() throws {
        let scan = TerminationScan(mountedDisks: { self.mounts }, describe: { mount in
            mount.path == self.first.mountPath ? nil : self.second
        }, readBlockers: { _ in
            XCTFail("The selected drive was not present")
            return []
        })
        XCTAssertEqual(try scan.blockers(for: .safeRelease, scope: VolumeScope(volume: first)), [])
    }
}
