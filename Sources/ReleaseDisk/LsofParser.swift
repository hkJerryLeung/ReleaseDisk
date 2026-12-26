import Foundation

struct LsofParser: Sendable {
    private struct Builder {
        var pid: Int32
        var command = ""
        var userID: UInt32 = 0
        var files = Set<BlockingFile>()
        var volumeIDs = Set<String>()
    }

    func parse(_ output: Data, volumes: [MountedVolume], expectedPID: Int32? = nil) -> [BlockingProcess] {
        guard !volumes.isEmpty else {
            return []
        }

        var builders: [Int32: Builder] = [:]
        var currentPID: Int32?
        var currentDescriptor = ""
        var currentAccessMode = BlockingAccessMode.unknown

        // lsof -F0 separates fields with NUL and records with a line break.
        // Walk the original buffer once instead of allocating a Data slice
        // for every field of every open file. Values can contain newlines.
        let complete = output.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            var start = 0
            var pendingName = false
            while start < bytes.count {
                let end = bytes[start...].firstIndex(of: 0) ?? bytes.count
                let fieldStart = start
                start = end + 1

                var key = fieldStart
                while key < end, bytes[key] == 10 || bytes[key] == 13 {
                    key += 1
                }
                guard key < end else { continue }
                // A focused preflight must account for every handle. A partial
                // or unrelated record could otherwise hide a new writer.
                if expectedPID != nil && end == bytes.count { return false }
                let value = String(decoding: bytes[(key + 1)..<end], as: UTF8.self)

                switch bytes[key] {
                case UInt8(ascii: "p"):
                    guard let pid = Int32(value) else {
                        if expectedPID != nil { return false }
                        currentPID = nil
                        continue
                    }
                    if let expectedPID, pid != expectedPID || pendingName { return false }
                    currentPID = pid
                    if builders[pid] == nil {
                        builders[pid] = Builder(pid: pid)
                    }
                    currentDescriptor = ""
                    currentAccessMode = .unknown

                case UInt8(ascii: "c"):
                    guard let pid = currentPID else { continue }
                    builders[pid]?.command = value

                case UInt8(ascii: "u"):
                    guard let pid = currentPID, let userID = UInt32(value) else { continue }
                    builders[pid]?.userID = userID

                case UInt8(ascii: "f"):
                    if expectedPID != nil {
                        guard currentPID != nil, !pendingName, !value.isEmpty else { return false }
                        pendingName = true
                    }
                    currentDescriptor = value
                    currentAccessMode = .unknown

                case UInt8(ascii: "a"):
                    if expectedPID != nil && !pendingName { return false }
                    currentAccessMode = BlockingAccessMode(lsofValue: value)

                case UInt8(ascii: "n"):
                    if expectedPID != nil && !pendingName { return false }
                    guard let pid = currentPID else { continue }

                    for volume in volumes where Self.path(value, isInside: volume.mountPath) {
                        pendingName = false
                        builders[pid]?.files.insert(
                            BlockingFile(
                                path: value,
                                descriptor: currentDescriptor,
                                accessMode: currentAccessMode
                            )
                        )
                        builders[pid]?.volumeIDs.insert(volume.id)
                    }
                    if pendingName { return false }

                default:
                    continue
                }
            }
            return !pendingName
        }
        guard complete else { return [] }

        return builders.values.compactMap { builder in
            guard !builder.files.isEmpty, !builder.volumeIDs.isEmpty else {
                return nil
            }

            return BlockingProcess(
                pid: builder.pid,
                command: builder.command.isEmpty ? "PID \(builder.pid)" : builder.command,
                userID: builder.userID,
                files: builder.files.sorted {
                    if $0.path == $1.path {
                        return $0.descriptor < $1.descriptor
                    }
                    return $0.path < $1.path
                },
                volumeIDs: builder.volumeIDs,
                identity: nil
            )
        }
        .sorted {
            let order = $0.command.localizedCaseInsensitiveCompare($1.command)
            return order == .orderedSame ? $0.pid < $1.pid : order == .orderedAscending
        }
    }

    private static func path(_ candidate: String, isInside mountPath: String) -> Bool {
        candidate == mountPath || candidate.hasPrefix(mountPath + "/")
    }
}
