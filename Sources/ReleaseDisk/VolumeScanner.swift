import Darwin
import Foundation

struct MountedDisk: Sendable {
    let path: String
    let devicePath: String

    var name: String {
        (path as NSString).lastPathComponent
    }
}

struct VolumeScanner: Sendable {
    private let runner = CommandRunner()

    func mountedDisks() throws -> [MountedDisk] {
        // Read the cached mount table without querying a possibly unresponsive disk.
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&mounts, MNT_NOWAIT)
        guard count > 0, let mounts else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { free(mounts) }

        return UnsafeBufferPointer(start: mounts, count: Int(count)).compactMap { mount in
            guard mount.f_flags & UInt32(MNT_LOCAL) != 0,
                  mount.f_flags & UInt32(MNT_DONTBROWSE) == 0
            else {
                return nil
            }

            let path = Self.mountString(mount.f_mntonname)
            let devicePath = Self.mountString(mount.f_mntfromname)
            guard path.hasPrefix("/Volumes/"), devicePath.hasPrefix("/dev/disk") else {
                return nil
            }
            return MountedDisk(path: path, devicePath: devicePath)
        }
    }

    func inspect(_ disk: MountedDisk) throws -> MountedVolume? {
        let output = try runner.run(
            executable: "/usr/sbin/diskutil",
            arguments: ["info", "-plist", disk.devicePath]
        )

        guard output.exitCode == 0, !output.outputWasTruncated else {
            let detail: CommandFailureDetail
            if output.outputWasTruncated {
                detail = .outputTooLarge
            } else {
                detail = output.standardError.isEmpty
                    ? .incompleteScan
                    : .message(output.standardError)
            }
            throw CommandRunnerError.failed(
                executable: "diskutil",
                exitCode: output.exitCode,
                detail: detail
            )
        }

        let propertyList = try PropertyListSerialization.propertyList(
            from: output.standardOutput,
            options: [],
            format: nil
        )

        guard let info = propertyList as? [String: Any],
              (info["Internal"] as? Bool) == false,
              (info["DiskImage"] as? Bool) != true
        else {
            return nil
        }

        guard let mountPath = info["MountPoint"] as? String,
              mountPath == disk.path,
              let deviceIdentifier = info["DeviceIdentifier"] as? String
        else {
            // Disk Arbitration can briefly lag behind the kernel's mount event.
            throw CommandRunnerError.failed(
                executable: "diskutil",
                exitCode: output.exitCode,
                detail: .incompleteScan
            )
        }

        let name = (info["VolumeName"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? disk.name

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

    private static func mountString<T>(_ storage: T) -> String {
        withUnsafeBytes(of: storage) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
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
