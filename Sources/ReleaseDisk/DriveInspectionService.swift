import AppKit
import Foundation

struct DriveInspectionService: Sendable {
    private let volumeScanner = VolumeScanner()
    private let lockScanner = LockScanner()
    private let terminator = ProcessTerminator()

    func inspect(retrying previous: InspectionSnapshot? = nil) async throws -> InspectionSnapshot {
        let mounts = try volumeScanner.mountedDisks()
        var inspections = previous?.volumes.filter {
            let volume = $0.volume
            return mounts.contains {
                $0.path == volume.mountPath && $0.devicePath == "/dev/\(volume.deviceIdentifier)"
            }
        } ?? []
        var failures: [DriveScanFailure] = []
        let inspected = Set(inspections.map(\.volume.mountPath))
        var pending = mounts.filter { !inspected.contains($0.path) }.makeIterator()

        // A slow disk must not hold up every other disk. Limit concurrent lsof processes.
        await withTaskGroup(of: Result<VolumeInspection?, DriveScanFailure>.self) { group in
            for _ in 0..<3 {
                if let mount = pending.next() {
                    group.addTask { inspectDisk(mount) }
                }
            }
            for await result in group {
                switch result {
                case .success(let inspection):
                    if let inspection { inspections.append(inspection) }
                case .failure(let failure):
                    failures.append(failure)
                }
                if let mount = pending.next() {
                    group.addTask { inspectDisk(mount) }
                }
            }
        }

        return InspectionSnapshot(
            volumes: inspections.sorted {
                $0.volume.name.localizedCaseInsensitiveCompare($1.volume.name) == .orderedAscending
            },
            scannedAt: Date(),
            scanFailures: failures.sorted { $0.mount.path < $1.mount.path }
        )
    }

    private func inspectDisk(_ mount: MountedDisk) -> Result<VolumeInspection?, DriveScanFailure> {
        do {
            guard let volume = try volumeScanner.inspect(mount) else { return .success(nil) }
            let blockers = try lockScanner.scan(volumes: [volume])
            return .success(VolumeInspection(volume: volume, blockers: blockers))
        } catch {
            return .failure(DriveScanFailure(mount: mount, cause: MonitorError(error)))
        }
    }

    func eject(_ volume: MountedVolume) throws {
        let scope = TerminationScope(volume: volume)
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
        scope: TerminationScope? = nil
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
