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
        let mounts = try volumeScanner.mountedDisks().filter { mount in
            scope.map { $0.mountPath == mount.path } ?? true
        }
        let volumes = try mounts.compactMap(volumeScanner.inspect)
        let scanVolumes: [MountedVolume]
        let currentVolumeID: String?

        if let scope {
            guard let currentVolume = volumes.first(where: {
                scope.matches($0)
            }) else {
                return terminator.terminate(
                    targets: targets,
                    verifiedCurrentBlockers: [],
                    mode: mode,
                    requiredVolumeID: scope.volumeID
                )
            }
            scanVolumes = [currentVolume]
            currentVolumeID = currentVolume.id
        } else {
            scanVolumes = volumes
            currentVolumeID = nil
        }

        let currentBlockers = try lockScanner.scan(volumes: scanVolumes)

        return terminator.terminate(
            targets: targets,
            verifiedCurrentBlockers: currentBlockers,
            mode: mode,
            requiredVolumeID: currentVolumeID
        )
    }
}
