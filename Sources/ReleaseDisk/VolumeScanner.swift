import Darwin
import DiskArbitration
import Foundation
import IOKit
import IOKit.storage

struct MountedDisk: Sendable {
    let path: String
    let devicePath: String

    var name: String {
        (path as NSString).lastPathComponent
    }
}

struct VolumeScanner: Sendable {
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

    func inspect(_ mount: MountedDisk) throws -> MountedVolume? {
        // Disk Arbitration already has the volume description. Querying diskutil
        // for each partition can block on an idle external drive spinning up.
        guard let session = DASessionCreate(nil),
              let disk = DADiskCreateFromBSDName(nil, session, mount.devicePath),
              let info = DADiskCopyDescription(disk) as? [String: Any] else {
            throw POSIXError(.ENODEV)
        }

        let bus = info[kDADiskDescriptionDeviceProtocolKey as String] as? String
        guard (info[kDADiskDescriptionDeviceInternalKey as String] as? Bool) == false,
              (info[kDADiskDescriptionVolumeNetworkKey as String] as? Bool) != true,
              bus != "Disk Image", bus != "Virtual Interface" else { return nil }

        guard let url = info[kDADiskDescriptionVolumePathKey as String] as? URL,
              url.path == mount.path,
              let id = info[kDADiskDescriptionMediaBSDNameKey as String] as? String,
              mount.devicePath == "/dev/\(id)" else {
            // The mount table and Disk Arbitration can differ briefly during a change.
            throw POSIXError(.ENODEV)
        }

        var volumeUUID: String?
        if let value = info[kDADiskDescriptionVolumeUUIDKey as String] as AnyObject?,
           CFGetTypeID(value) == CFUUIDGetTypeID() {
            volumeUUID = CFUUIDCreateString(nil, (value as! CFUUID)) as String
        }
        let name = info[kDADiskDescriptionVolumeNameKey as String] as? String
        return MountedVolume(
            id: id,
            name: name.flatMap { $0.isEmpty ? nil : $0 } ?? mount.name,
            mountPath: mount.path,
            deviceIdentifier: id,
            storageKind: Self.storageKind(of: disk),
            busProtocol: bus,
            filesystem: info[kDADiskDescriptionVolumeKindKey as String] as? String,
            totalSize: (info[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value,
            volumeUUID: volumeUUID
        )
    }

    private static func storageKind(of disk: DADisk) -> StorageKind {
        let media = DADiskCopyIOMedia(disk)
        guard media != IO_OBJECT_NULL else { return .unknown }
        defer { IOObjectRelease(media) }
        let characteristics = IORegistryEntrySearchCFProperty(
            media, kIOServicePlane, kIOPropertyDeviceCharacteristicsKey as CFString, nil,
            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        ) as? [String: Any]
        switch characteristics?[kIOPropertyMediumTypeKey] as? String {
        case kIOPropertyMediumTypeSolidStateKey: return .solidState
        case kIOPropertyMediumTypeRotationalKey: return .rotational
        default: return .unknown
        }
    }

    private static func mountString<T>(_ storage: T) -> String {
        withUnsafeBytes(of: storage) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}
