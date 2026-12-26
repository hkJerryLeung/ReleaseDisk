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

    init(lsofByte: UInt8) {
        switch lsofByte {
        case UInt8(ascii: "r"):
            self = .read
        case UInt8(ascii: "w"):
            self = .write
        case UInt8(ascii: "u"):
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
    private(set) var identity: ProcessIdentity?
    private let displayIndex: Int
    let isWriting: Bool
    let hasOnlyReadHandles: Bool

    init(pid: Int32, command: String, userID: UInt32, files: [BlockingFile],
         volumeIDs: Set<String>, identity: ProcessIdentity?) {
        self.pid = pid
        self.command = command
        self.userID = userID
        self.files = files
        self.volumeIDs = volumeIDs
        self.identity = identity

        // Handles are immutable for this scan. Prefer the first writer, then
        // the working directory, then the first file in the original order.
        var directory: Int?
        var writer: Int?
        var readOnly = !files.isEmpty
        for index in files.indices {
            let mode = files[index].accessMode
            if mode != .read { readOnly = false }
            if mode.isWriting {
                writer = index
                break
            }
            if directory == nil && files[index].isWorkingDirectory { directory = index }
        }
        displayIndex = writer ?? directory ?? 0
        isWriting = writer != nil
        hasOnlyReadHandles = readOnly
    }

    func withIdentity(_ identity: ProcessIdentity?) -> Self {
        var copy = self
        copy.identity = identity
        return copy
    }

    var displayFile: BlockingFile? {
        files.isEmpty ? nil : files[displayIndex]
    }

    var paths: [String] {
        files.map(\.path)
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
    var scope: VolumeScope { VolumeScope(volume: volume) }

    let volume: MountedVolume
    let blockers: [BlockingProcess]
    let writerCount: Int

    init(volume: MountedVolume, blockers: [BlockingProcess]) {
        self.volume = volume
        self.blockers = blockers
        writerCount = blockers.reduce(0) { $0 + ($1.isWriting ? 1 : 0) }
    }
}

struct VolumeScope: Hashable, Sendable {
    let volumeID: String
    let deviceIdentifier: String
    let mountPath: String
    let volumeUUID: String?

    init(volume: MountedVolume) {
        volumeID = volume.id
        deviceIdentifier = volume.deviceIdentifier
        mountPath = volume.mountPath
        volumeUUID = volume.volumeUUID
    }

    func matches(_ volume: MountedVolume) -> Bool {
        self == VolumeScope(volume: volume)
    }
}

struct InspectionSnapshot: Sendable {
    let volumes: [VolumeInspection]
    let scannedAt: Date
    let scanFailures: [DriveScanFailure]

    let uniqueBlockerCount: Int
    private let repeatedNames: Set<String>

    func displayName(for volume: MountedVolume, includeDevice: Bool = false) -> String {
        includeDevice || repeatedNames.contains(volume.name) ? "\(volume.name) (\(volume.deviceIdentifier))" : volume.name
    }

    init(volumes: [VolumeInspection], scannedAt: Date, scanFailures: [DriveScanFailure]) {
        self.volumes = volumes
        self.scannedAt = scannedAt
        self.scanFailures = scanFailures
        // The menu only needs a count. A process can hold files on several drives.
        var pids = Set<Int32>()
        var names = Set<String>()
        var duplicates = Set<String>()
        for inspection in volumes {
            if !names.insert(inspection.volume.name).inserted {
                duplicates.insert(inspection.volume.name)
            }
            for blocker in inspection.blockers {
                pids.insert(blocker.pid)
            }
        }
        uniqueBlockerCount = pids.count
        repeatedNames = duplicates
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
    case writeAccessChanged
    case finderNotReadOnly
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

struct EjectTarget: Equatable, Sendable {
    let requestID = UUID()
    let volume: MountedVolume
    let displayName: String
}

enum MonitorStatus: Sendable {
    case noEligible
    case revalidating
    case terminationFailed(MonitorError)
    case terminationResults(
        succeeded: Int,
        failures: [TerminationOutcome]
    )
    case ejecting(EjectTarget)
    case ejected(EjectTarget)
    case ejectFailed(EjectTarget)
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
