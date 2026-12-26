import AppKit
import Foundation

struct DriveInspectionService: Sendable {
    private let volumeScanner = VolumeScanner()
    private let lockScanner = LockScanner()
    private let terminator = ProcessTerminator()

    func inspect(retrying previous: InspectionSnapshot? = nil,
                 onVolume: DriveScan.Progress) async throws -> InspectionSnapshot {
        try await DriveScan(
            describe: { try volumeScanner.inspect($0) },
            readBlockers: { try lockScanner.scan(volumes: [$0]) }
        ).inspect(volumeScanner.mountedDisks(), retrying: previous, onVolume: onVolume)
    }

    func eject(_ volume: MountedVolume) throws {
        let scope = VolumeScope(volume: volume)
        guard let mount = try volumeScanner.mountedDisks().first(where: {
            $0.path == volume.mountPath && $0.devicePath == "/dev/\(volume.deviceIdentifier)"
        }), let current = try volumeScanner.inspect(mount), scope.matches(current) else {
            throw POSIXError(.ENODEV)
        }

        // Ask macOS for a normal eject. Never force unmount or terminate a process here.
        try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: current.mountPath, isDirectory: true))
    }

    func terminate(
        targets: [BlockingProcess],
        mode: ProcessTerminationMode = .normal,
        scope: VolumeScope? = nil
    ) throws -> [TerminationOutcome] {
        let selectedPID = targets.count == 1 ? targets.first?.pid : nil
        let scan = TerminationScan(
            mountedDisks: volumeScanner.mountedDisks,
            describe: volumeScanner.inspect,
            readBlockers: { try lockScanner.scan(volumes: $0, onlyPID: selectedPID) }
        )
        let currentBlockers = try scan.blockers(for: mode, scope: scope)

        return terminator.terminate(
            targets: targets,
            verifiedCurrentBlockers: currentBlockers,
            mode: mode,
            requiredVolumeID: scope?.volumeID
        )
    }
}
