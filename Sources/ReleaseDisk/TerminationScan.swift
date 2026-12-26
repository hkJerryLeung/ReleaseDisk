import Foundation

struct TerminationScan {
    let mountedDisks: () throws -> [MountedDisk]
    let describe: (MountedDisk) throws -> MountedVolume?
    let readBlockers: ([MountedVolume]) throws -> [BlockingProcess]

    func blockers(for mode: ProcessTerminationMode, scope: VolumeScope?) throws -> [BlockingProcess] {
        // Relaunching Finder affects every external drive it has open. Keep
        // the selected drive as a required match even when checking the rest.
        let restriction = mode == .safeRelease ? nil : scope
        let volumes = try currentVolumes(restrictedTo: restriction)
        if let scope, !volumes.contains(where: scope.matches) { return [] }

        let blockers = try readBlockers(volumes)
        guard !blockers.isEmpty else { return [] }
        let confirmed = try currentVolumes(restrictedTo: restriction)
        guard Set(volumes.map(VolumeScope.init)) == Set(confirmed.map(VolumeScope.init)) else {
            throw POSIXError(.ENODEV)
        }
        return blockers
    }

    private func currentVolumes(restrictedTo scope: VolumeScope?) throws -> [MountedVolume] {
        let mounts = try mountedDisks().filter { mount in
            scope.map { $0.mountPath == mount.path } ?? true
        }
        let volumes = try mounts.compactMap(describe)
        if let scope { return volumes.filter(scope.matches) }
        return volumes
    }
}
