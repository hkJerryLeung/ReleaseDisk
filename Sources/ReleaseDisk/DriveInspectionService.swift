import Foundation

struct DriveInspectionService: Sendable {
    private let volumeScanner = VolumeScanner()
    private let lockScanner = LockScanner()
    private let terminator = ProcessTerminator()

    func inspect(retrying previous: InspectionSnapshot? = nil) throws -> InspectionSnapshot {
        let mounts = try volumeScanner.mountedDisks()
        var inspections = previous?.volumes.filter {
            let volume = $0.volume
            return mounts.contains {
                $0.path == volume.mountPath && $0.devicePath == "/dev/\(volume.deviceIdentifier)"
            }
        } ?? []
        var failures: [DriveScanFailure] = []
        let failedPaths = previous.map { Set($0.scanFailures.map(\.mount.path)) }

        for mount in mounts where failedPaths?.contains(mount.path) ?? true {
            do {
                guard let volume = try volumeScanner.inspect(mount) else {
                    continue
                }
                let blockers = try lockScanner.scan(volumes: [volume])
                inspections.append(VolumeInspection(volume: volume, blockers: blockers))
            } catch {
                failures.append(DriveScanFailure(mount: mount, cause: MonitorError(error)))
            }
        }

        return InspectionSnapshot(
            volumes: inspections.sorted {
                $0.volume.name.localizedCaseInsensitiveCompare($1.volume.name) == .orderedAscending
            },
            scannedAt: Date(),
            scanFailures: failures
        )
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
