import Darwin
import XCTest
@testable import ReleaseDisk

final class TerminationPolicyTests: XCTestCase {
    private let policy = TerminationPolicy(
        currentUserID: 501,
        currentProcessID: 999
    )

    func testAllowsVerifiedUserProcess() {
        let process = makeProcess(
            pid: 123,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node"
        )

        XCTAssertEqual(policy.eligibility(of: process), .allowed)
    }

    func testProtectsSelfButAllowsRootAndAppleSystemAttempts() {
        let own = makeProcess(
            pid: 999,
            command: "ReleaseDisk",
            userID: 501,
            executablePath: "/Applications/ReleaseDisk.app/Contents/MacOS/ReleaseDisk"
        )
        let root = makeProcess(
            pid: 321,
            command: "backupd",
            userID: 0,
            executablePath: "/System/Library/CoreServices/backupd"
        )
        let apple = makeProcess(
            pid: 654,
            command: "helper",
            userID: 501,
            executablePath: "/System/Library/PrivateFrameworks/helper"
        )

        XCTAssertEqual(
            policy.eligibility(of: own),
            .protected(reason: .selfProcess)
        )
        XCTAssertEqual(policy.eligibility(of: root), .allowed)
        XCTAssertEqual(policy.eligibility(of: apple), .allowed)
        XCTAssertEqual(policy.classification(of: root), .otherUser)
        XCTAssertEqual(policy.classification(of: apple), .appleProcess)
    }

    func testProtectsProcessWhenIdentityCannotBeVerified() {
        let process = BlockingProcess(
            pid: 456,
            command: "node",
            userID: 501,
            files: [
                BlockingFile(
                    path: "/Volumes/Work/file",
                    descriptor: "3",
                    accessMode: .read
                )
            ],
            volumeIDs: ["disk-test"],
            identity: nil
        )

        XCTAssertNotEqual(policy.eligibility(of: process), .allowed)
    }

    func testAllowsAppleDaemonsOutsideSystemLibrary() {
        let libexecDaemon = makeProcess(
            pid: 700,
            command: "apple-daemon",
            userID: 501,
            executablePath: "/usr/libexec/apple-daemon"
        )
        let systemAdminDaemon = makeProcess(
            pid: 701,
            command: "apple-helper",
            userID: 501,
            executablePath: "/usr/sbin/apple-helper"
        )
        let appleLibraryTool = makeProcess(
            pid: 702,
            command: "apple-library-tool",
            userID: 501,
            executablePath: "/Library/Apple/System/Library/CoreServices/tool"
        )

        XCTAssertEqual(policy.eligibility(of: libexecDaemon), .allowed)
        XCTAssertEqual(policy.eligibility(of: systemAdminDaemon), .allowed)
        XCTAssertEqual(policy.eligibility(of: appleLibraryTool), .allowed)
        XCTAssertEqual(policy.classification(of: libexecDaemon), .appleProcess)
        XCTAssertEqual(policy.classification(of: systemAdminDaemon), .appleProcess)
        XCTAssertEqual(policy.classification(of: appleLibraryTool), .appleProcess)
    }

    func testOffersSafeReleaseOnlyForVerifiedReadOnlyFinder() {
        let finderPath =
            "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"
        let readOnlyFinder = makeProcess(
            pid: 710,
            command: "Finder",
            userID: 501,
            executablePath: finderPath,
            isSystemProcess: true
        )
        let writingFinder = makeProcess(
            pid: 711,
            command: "Finder",
            userID: 501,
            executablePath: finderPath,
            accessMode: .write,
            isSystemProcess: true
        )
        let unknownAccessFinder = makeProcess(
            pid: 712,
            command: "Finder",
            userID: 501,
            executablePath: finderPath,
            accessMode: .unknown,
            isSystemProcess: true
        )
        let wrongPathFinder = makeProcess(
            pid: 713,
            command: "Finder",
            userID: 501,
            executablePath: "/Applications/Finder.app/Contents/MacOS/Finder",
            isSystemProcess: true
        )

        XCTAssertEqual(policy.eligibility(of: readOnlyFinder), .safeRelease)
        XCTAssertEqual(
            policy.eligibility(of: writingFinder),
            .allowed
        )
        XCTAssertEqual(
            policy.eligibility(of: unknownAccessFinder),
            .allowed
        )
        XCTAssertEqual(
            policy.eligibility(of: wrongPathFinder),
            .allowed
        )
    }

    func testRejectsPIDReuseBeforeSendingSignal() {
        let target = makeProcess(
            pid: 999_999,
            command: "old",
            userID: 501,
            executablePath: "/tmp/old",
            startSeconds: 100
        )
        let reusedPID = makeProcess(
            pid: 999_999,
            command: "new",
            userID: 501,
            executablePath: "/tmp/new",
            startSeconds: 200
        )

        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in reusedPID.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )
        let result = terminator.terminate(
            targets: [target],
            verifiedCurrentBlockers: [reusedPID],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(recorder.signals.isEmpty)
        XCTAssertFalse(result[0].succeeded)
        XCTAssertEqual(result[0].message, .identityChanged)
    }

    func testNewWriteAccessRequiresAnotherReviewBeforeNormalStop() {
        for origin in [BlockingAccessMode.read, .unknown] {
            for now in [BlockingAccessMode.write, .readWrite] {
                let before = makeProcess(pid: 123, command: "Editor", userID: 501,
                                         executablePath: "/Applications/Editor", accessMode: origin)
                let writer = makeProcess(pid: 123, command: "Editor", userID: 501,
                                         executablePath: "/Applications/Editor", accessMode: now)
                let recorder = SignalRecorder()
                let terminator = ProcessTerminator(policy: policy, identityProvider: { _ in writer.identity },
                                                   signalSender: { recorder.send(pid: $0, signal: $1) })
                let changed = terminator.terminate(targets: [before], verifiedCurrentBlockers: [writer],
                                                   mode: .normal, requiredVolumeID: "disk-test")
                XCTAssertEqual(changed.map(\.succeeded), [false])
                XCTAssertEqual(changed.map(\.message), [.writeAccessChanged])
                XCTAssertTrue(recorder.signals.isEmpty)
                let reviewed = terminator.terminate(targets: [writer], verifiedCurrentBlockers: [writer],
                                                    mode: .normal, requiredVolumeID: "disk-test")
                XCTAssertEqual(reviewed.map(\.message), [.signalSent(.normal)])
                XCTAssertEqual(recorder.signals, [SIGTERM])
            }
        }
    }

    func testNormalModeSendsSIGTERM() {
        let process = makeProcess(
            pid: 123,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node"
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .normal,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(recorder.signals, [SIGTERM])
        XCTAssertEqual(result.map(\.message), [.signalSent(.normal)])
    }

    func testAppleSystemProcessSupportsStopAndKill() {
        let process = makeProcess(
            pid: 68_462,
            command: "QuickTime Player",
            userID: 501,
            executablePath:
                "/System/Applications/QuickTime Player.app/Contents/MacOS/QuickTime Player"
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let stopResult = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .normal,
            requiredVolumeID: "disk-test"
        )
        let killResult = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(policy.classification(of: process), .appleProcess)
        XCTAssertEqual(recorder.signals, [SIGTERM, SIGKILL])
        XCTAssertEqual(stopResult.map(\.message), [.signalSent(.normal)])
        XCTAssertEqual(killResult.map(\.message), [.signalSent(.force)])
    }

    func testPermissionFailureIsReportedAfterSystemProcessAttempt() {
        let process = makeProcess(
            pid: 321,
            command: "backupd",
            userID: 0,
            executablePath: "/System/Library/CoreServices/backupd",
            isSystemProcess: true
        )
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { _, _ in
                errno = EPERM
                return -1
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertFalse(result[0].succeeded)
        if case .systemError(let message) = result[0].message {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected the macOS permission error to be reported")
        }
    }

    func testSafeReleaseSendsSIGTERMOnlyToVerifiedFinder() {
        let process = makeProcess(
            pid: 720,
            command: "Finder",
            userID: 501,
            executablePath:
                "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
            isSystemProcess: true
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .safeRelease,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(recorder.signals, [SIGTERM])
        XCTAssertEqual(result.map(\.message), [.signalSent(.safeRelease)])
    }

    func testFinderCanBeForceQuitAfterConfirmation() {
        let process = makeProcess(
            pid: 721,
            command: "Finder",
            userID: 501,
            executablePath:
                "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder",
            isSystemProcess: true
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(recorder.signals, [SIGKILL])
        XCTAssertTrue(result[0].succeeded)
        XCTAssertEqual(result[0].message, .signalSent(.force))
    }

    func testSafeReleaseModeRejectsRegularUserProcesses() {
        let process = makeProcess(
            pid: 722,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node"
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .safeRelease,
            requiredVolumeID: "disk-test"
        )

        XCTAssertTrue(recorder.signals.isEmpty)
        XCTAssertFalse(result[0].succeeded)
        XCTAssertEqual(result[0].message, .protected(.protectedProcess))
    }

    func testForceModeSendsSIGKILLOnlyOnceForDuplicatePID() {
        let process = makeProcess(
            pid: 124,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node"
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process, process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(recorder.signals, [SIGKILL])
        XCTAssertEqual(result.map(\.message), [.signalSent(.force)])
    }

    func testForceModeAllowsClassifiedProtectedProcess() {
        let process = makeProcess(
            pid: 125,
            command: "backupd",
            userID: 501,
            executablePath: "/Applications/backupd"
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in process.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertEqual(recorder.signals, [SIGKILL])
        XCTAssertTrue(result[0].succeeded)
        XCTAssertEqual(result[0].message, .signalSent(.force))
    }

    func testForceModeFailsClosedWhenImmediatePreflightChanges() {
        let process = makeProcess(
            pid: 127,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node"
        )
        let changedIdentity = ProcessIdentity(
            pid: process.pid,
            parentPID: 1,
            userID: 501,
            startSeconds: 999,
            startMicroseconds: 0,
            executablePath: "/opt/homebrew/bin/node",
            isSystemProcess: false
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in changedIdentity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [process],
            verifiedCurrentBlockers: [process],
            mode: .force,
            requiredVolumeID: "disk-test"
        )

        XCTAssertTrue(recorder.signals.isEmpty)
        XCTAssertFalse(result[0].succeeded)
        XCTAssertEqual(result[0].message, .preflightFailed)
    }

    func testVolumeScopeFailsClosedWhenProcessMovedToAnotherVolume() {
        let target = makeProcess(
            pid: 126,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node",
            volumeIDs: ["disk-a"]
        )
        let moved = makeProcess(
            pid: 126,
            command: "node",
            userID: 501,
            executablePath: "/opt/homebrew/bin/node",
            volumeIDs: ["disk-b"]
        )
        let recorder = SignalRecorder()
        let terminator = ProcessTerminator(
            policy: policy,
            identityProvider: { _ in moved.identity },
            signalSender: { pid, signal in
                recorder.send(pid: pid, signal: signal)
            }
        )

        let result = terminator.terminate(
            targets: [target],
            verifiedCurrentBlockers: [moved],
            mode: .force,
            requiredVolumeID: "disk-a"
        )

        XCTAssertTrue(recorder.signals.isEmpty)
        XCTAssertTrue(result[0].succeeded)
        XCTAssertEqual(result[0].message, .noLongerBlocking)
    }

    func testVolumeScopeRequiresMatchingDeviceAndMountPath() {
        let volume = makeVolume(
            id: "disk9s1",
            mountPath: "/Volumes/Work"
        )
        let scope = VolumeScope(volume: volume)

        XCTAssertTrue(scope.matches(volume))
        XCTAssertFalse(
            scope.matches(
                makeVolume(
                    id: "disk9s1",
                    mountPath: "/Volumes/Renamed"
                )
            )
        )
        XCTAssertFalse(
            scope.matches(
                makeVolume(
                    id: "disk10s1",
                    mountPath: "/Volumes/Work"
                )
            )
        )
    }

    private func makeProcess(
        pid: Int32,
        command: String,
        userID: UInt32,
        executablePath: String,
        startSeconds: UInt64 = 100,
        volumeIDs: Set<String> = ["disk-test"],
        accessMode: BlockingAccessMode = .read,
        isSystemProcess: Bool = false
    ) -> BlockingProcess {
        BlockingProcess(
            pid: pid,
            command: command,
            userID: userID,
            files: [
                BlockingFile(
                    path: "/Volumes/Work/file",
                    descriptor: "3",
                    accessMode: accessMode
                )
            ],
            volumeIDs: volumeIDs,
            identity: ProcessIdentity(
                pid: pid,
                parentPID: 1,
                userID: userID,
                startSeconds: startSeconds,
                startMicroseconds: 0,
                executablePath: executablePath,
                isSystemProcess: isSystemProcess
            )
        )
    }

    private func makeVolume(
        id: String,
        mountPath: String
    ) -> MountedVolume {
        MountedVolume(
            id: id,
            name: URL(fileURLWithPath: mountPath).lastPathComponent,
            mountPath: mountPath,
            deviceIdentifier: id,
            storageKind: .solidState,
            busProtocol: "USB",
            filesystem: "apfs",
            totalSize: nil
        )
    }
}

private final class SignalRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedSignals: [Int32] = []

    var signals: [Int32] {
        lock.withLock {
            recordedSignals
        }
    }

    func send(pid: Int32, signal: Int32) -> Int32 {
        lock.withLock {
            recordedSignals.append(signal)
        }
        return 0
    }
}
