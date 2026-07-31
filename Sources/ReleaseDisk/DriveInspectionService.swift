import Foundation

struct DriveInspectionService: Sendable {
    private let volumeScanner = VolumeScanner()
    private let lockScanner = LockScanner()
    private let terminator = ProcessTerminator()

    func inspect() throws -> InspectionSnapshot {
        let volumes = try volumeScanner.scan()
        let blockers = try lockScanner.scan(volumes: volumes)

        let inspections = volumes.map { volume in
            VolumeInspection(
                volume: volume,
                blockers: blockers.filter { $0.blocks(volume: volume) }
            )
        }

        return InspectionSnapshot(volumes: inspections, scannedAt: Date())
    }

    func terminate(
        targets: [BlockingProcess],
        mode: ProcessTerminationMode = .normal,
        scope: TerminationScope? = nil
    ) throws -> [TerminationOutcome] {
        let volumes = try volumeScanner.scan()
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
