import Foundation

struct VolumeScanner: Sendable {
    private let runner = CommandRunner()

    func scan() throws -> [MountedVolume] {
        let resourceKeys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeIsLocalKey
        ]

        guard let mountedURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(resourceKeys),
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var volumes: [MountedVolume] = []

        for url in mountedURLs where url.path.hasPrefix("/Volumes/") {
            guard let volume = try inspectVolume(at: url) else {
                continue
            }
            volumes.append(volume)
        }

        return volumes.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func inspectVolume(at url: URL) throws -> MountedVolume? {
        let output = try runner.run(
            executable: "/usr/sbin/diskutil",
            arguments: ["info", "-plist", url.path]
        )

        guard output.exitCode == 0 else {
            return nil
        }

        let propertyList = try PropertyListSerialization.propertyList(
            from: output.standardOutput,
            options: [],
            format: nil
        )

        guard let info = propertyList as? [String: Any],
              (info["Internal"] as? Bool) == false,
              (info["DiskImage"] as? Bool) != true,
              let mountPath = info["MountPoint"] as? String,
              !mountPath.isEmpty,
              let deviceIdentifier = info["DeviceIdentifier"] as? String
        else {
            return nil
        }

        let name = (info["VolumeName"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? url.lastPathComponent

        let storageKind: StorageKind
        if let solidState = info["SolidState"] as? Bool {
            storageKind = solidState ? .solidState : .rotational
        } else {
            storageKind = .unknown
        }

        return MountedVolume(
            id: deviceIdentifier,
            name: name,
            mountPath: mountPath,
            deviceIdentifier: deviceIdentifier,
            storageKind: storageKind,
            busProtocol: info["BusProtocol"] as? String,
            filesystem: info["FilesystemType"] as? String,
            totalSize: Self.int64(from: info["TotalSize"])
        )
    }

    private static func int64(from value: Any?) -> Int64? {
        if let value = value as? Int64 {
            return value
        }
        if let value = value as? Int {
            return Int64(value)
        }
        if let value = value as? NSNumber {
            return value.int64Value
        }
        return nil
    }
}
