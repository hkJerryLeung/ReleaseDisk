import Foundation

struct DriveScan: Sendable {
    typealias Progress = @MainActor @Sendable (VolumeInspection) -> Void

    let describe: @Sendable (MountedDisk) throws -> MountedVolume?
    let readBlockers: @Sendable (MountedVolume) async throws -> [BlockingProcess]

    func inspect(_ mounts: [MountedDisk], retrying previous: InspectionSnapshot? = nil,
                 onVolume: Progress = { _ in }) async -> InspectionSnapshot {
        let known = Dictionary((previous?.volumes ?? []).map { ($0.scope, $0) },
                               uniquingKeysWith: { first, _ in first })
        var inspections: [VolumeInspection] = []
        var failures: [DriveScanFailure] = []
        var pending = mounts.makeIterator()

        // A slow disk must not hold up every other disk. Limit concurrent lsof processes.
        await withTaskGroup(of: Result<VolumeInspection?, DriveScanFailure>.self) { group in
            for _ in 0..<3 {
                if let mount = pending.next() {
                    group.addTask { await inspectDisk(mount, reusing: known) }
                }
            }
            for await result in group {
                if let mount = pending.next() {
                    group.addTask { await inspectDisk(mount, reusing: known) }
                }
                switch result {
                case .success(let inspection):
                    if let inspection {
                        inspections.append(inspection)
                        if !group.isEmpty { await onVolume(inspection) }
                    }
                case .failure(let failure):
                    failures.append(failure)
                }
            }
        }

        return InspectionSnapshot(
            volumes: inspections.sorted(by: Self.displayOrder),
            scannedAt: Date(),
            scanFailures: failures.sorted { $0.mount.path < $1.mount.path }
        )
    }

    static func displayOrder(_ lhs: VolumeInspection, _ rhs: VolumeInspection) -> Bool {
        let names = lhs.volume.name.localizedCaseInsensitiveCompare(rhs.volume.name)
        if names != .orderedSame { return names == .orderedAscending }
        if lhs.volume.mountPath != rhs.volume.mountPath { return lhs.volume.mountPath < rhs.volume.mountPath }
        return lhs.id < rhs.id
    }

    private func inspectDisk(_ mount: MountedDisk, reusing known: [VolumeScope: VolumeInspection]) async
        -> Result<VolumeInspection?, DriveScanFailure> {
        do {
            guard let volume = try describe(mount) else { return .success(nil) }
            // Both the device and mount path can be reused during the retry delay.
            // Re-read Disk Arbitration and only skip lsof for a known volume.
            if volume.volumeUUID?.isEmpty == false, let cached = known[VolumeScope(volume: volume)] {
                return .success(VolumeInspection(volume: volume, blockers: cached.blockers))
            }
            let blockers = try await readBlockers(volume)
            return .success(VolumeInspection(volume: volume, blockers: blockers))
        } catch {
            return .failure(DriveScanFailure(mount: mount, cause: MonitorError(error)))
        }
    }
}
