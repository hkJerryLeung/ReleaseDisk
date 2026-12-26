import Foundation

enum StorageKind: String, Sendable {
    case solidState
    case rotational
    case unknown

    var localizedNameKey: L10nKey? {
        switch self {
        case .solidState:
            return nil
        case .rotational:
            return nil
        case .unknown:
            return .externalDrive
        }
    }

    var systemImage: String {
        switch self {
        case .solidState:
            return "externaldrive.fill"
        case .rotational, .unknown:
            return "externaldrive"
        }
    }
}

struct MountedVolume: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let mountPath: String
    let deviceIdentifier: String
    let storageKind: StorageKind
    let busProtocol: String?
    let filesystem: String?
    let totalSize: Int64?
    var volumeUUID: String? = nil
}

enum BlockingAccessMode: String, Hashable, Sendable {
    case read
    case write
    case readWrite
    case unknown

    init(lsofValue: String) {
        switch lsofValue {
        case "r":
            self = .read
        case "w":
            self = .write
        case "u":
            self = .readWrite
        default:
            self = .unknown
        }
    }

    var isWriting: Bool {
        self == .write || self == .readWrite
    }
}

struct BlockingFile: Hashable, Sendable {
    let path: String
    let descriptor: String
    let accessMode: BlockingAccessMode

    var isWorkingDirectory: Bool {
        descriptor == "cwd"
    }
}

struct ProcessIdentity: Hashable, Sendable {
    let pid: Int32
    let parentPID: Int32
    let userID: UInt32
    let startSeconds: UInt64
    let startMicroseconds: UInt64
    let executablePath: String
    let isSystemProcess: Bool
}

struct BlockingProcess: Identifiable, Hashable, Sendable {
    var id: Int32 { pid }

    let pid: Int32
    let command: String
    let userID: UInt32
    let files: [BlockingFile]
    let volumeIDs: Set<String>
    let identity: ProcessIdentity?

    var paths: [String] {
        files.map(\.path)
    }

    var isWriting: Bool {
        files.contains { $0.accessMode.isWriting }
    }

    var hasWorkingDirectory: Bool {
        files.contains { $0.isWorkingDirectory }
    }

    func blocks(volume: MountedVolume) -> Bool {
        volumeIDs.contains(volume.id)
    }
}

struct VolumeInspection: Identifiable, Hashable, Sendable {
    var id: String { volume.id }

    let volume: MountedVolume
    let blockers: [BlockingProcess]
}

struct TerminationScope: Equatable, Sendable {
    let volumeID: String
    let mountPath: String
    let volumeUUID: String?

    init(volume: MountedVolume) {
        volumeID = volume.id
        mountPath = volume.mountPath
        volumeUUID = volume.volumeUUID
    }

    func matches(_ volume: MountedVolume) -> Bool {
        volume.id == volumeID && volume.mountPath == mountPath && volume.volumeUUID == volumeUUID
    }
}

struct InspectionSnapshot: Sendable {
    let volumes: [VolumeInspection]
    let scannedAt: Date
    let scanFailures: [DriveScanFailure]

    let uniqueBlockerCount: Int

    init(volumes: [VolumeInspection], scannedAt: Date, scanFailures: [DriveScanFailure]) {
        self.volumes = volumes
        self.scannedAt = scannedAt
        self.scanFailures = scanFailures
        // The menu only needs a count. A process can hold files on several drives.
        var pids = Set<Int32>()
        for inspection in volumes {
            for blocker in inspection.blockers {
                pids.insert(blocker.pid)
            }
        }
        uniqueBlockerCount = pids.count
    }
}

enum ProcessTerminationMode: Equatable, Sendable {
    case normal
    case force
    case safeRelease
}

enum TerminationMessage: Equatable, Sendable {
    case noLongerBlocking
    case identityChanged
    case protected(ProtectionReason)
    case preflightFailed
    case signalSent(ProcessTerminationMode)
    case alreadyStopped
    case systemError(String)
}

struct TerminationOutcome: Identifiable, Sendable {
    var id: Int32 { pid }

    let pid: Int32
    let command: String
    let succeeded: Bool
    let message: TerminationMessage
}

enum MonitorStatus: Sendable {
    case noEligible
    case revalidating
    case terminationFailed(MonitorError)
    case terminationResults(
        succeeded: Int,
        failures: [TerminationOutcome]
    )
    case ejecting(String)
    case ejected(String)
    case ejectFailed(String)
}

enum MonitorError: Sendable {
    case command(CommandRunnerError)
    case generic(String)
    case driveScanFailures([DriveScanFailure])

    init(_ error: Error) {
        if let commandError = error as? CommandRunnerError {
            self = .command(commandError)
        } else {
            self = .generic(error.localizedDescription)
        }
    }
}

struct DriveScanFailure: Error, Sendable {
    let mount: MountedDisk
    let cause: MonitorError
}
