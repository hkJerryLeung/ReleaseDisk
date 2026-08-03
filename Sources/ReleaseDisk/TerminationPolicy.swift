import Darwin
import Foundation

enum ProtectionReason: String, Equatable, Sendable {
    case coreProcess
    case selfProcess
    case unknownIdentity
    case otherUser
    case systemProcess
    case appleProcess
    case protectedProcess
}

enum TerminationEligibility: Equatable, Sendable {
    case allowed
    case safeRelease
    case protected(reason: ProtectionReason)
}

struct TerminationPolicy: Sendable {
    let currentUserID: UInt32
    let currentProcessID: Int32

    private static let protectedCommands: Set<String> = [
        "backupd",
        "ControlCenter",
        "diskarbitrationd",
        "Dock",
        "fseventsd",
        "kernel_task",
        "launchd",
        "loginwindow",
        "mds",
        "mds_stores",
        "mdworker",
        "mdworker_shared",
        "ReleaseDisk",
        "SystemUIServer",
        "WindowServer"
    ]

    private static let protectedExecutablePrefixes = [
        "/System/",
        "/usr/libexec/",
        "/usr/sbin/",
        "/Library/Apple/",
        "/Library/SystemExtensions/"
    ]

    private static let finderExecutablePath =
        "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"

    init(
        currentUserID: UInt32 = UInt32(getuid()),
        currentProcessID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        self.currentUserID = currentUserID
        self.currentProcessID = currentProcessID
    }

    func eligibility(of process: BlockingProcess) -> TerminationEligibility {
        if process.pid <= 1 {
            return .protected(reason: .coreProcess)
        }

        if process.pid == currentProcessID {
            return .protected(reason: .selfProcess)
        }

        guard let identity = process.identity else {
            return .protected(reason: .unknownIdentity)
        }

        if process.userID != currentUserID || identity.userID != currentUserID {
            return .protected(reason: .otherUser)
        }

        if process.command == "Finder",
           identity.executablePath == Self.finderExecutablePath,
           !process.files.isEmpty,
           process.files.allSatisfy({ $0.accessMode == .read })
        {
            return .safeRelease
        }

        if identity.isSystemProcess {
            return .protected(reason: .systemProcess)
        }

        if Self.protectedExecutablePrefixes.contains(where: {
            identity.executablePath.hasPrefix($0)
        }) {
            return .protected(reason: .appleProcess)
        }

        if Self.protectedCommands.contains(process.command) {
            return .protected(reason: .protectedProcess)
        }

        return .allowed
    }
}
