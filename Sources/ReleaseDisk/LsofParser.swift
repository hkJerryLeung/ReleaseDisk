import Foundation

struct LsofParser: Sendable {
    // Each PID has one accumulator within a single parse. Keep a reference
    // while reading its files so each field need not look up the PID again.
    private final class Builder {
        let pid: Int32
        var command = ""
        var userID: UInt32 = 0
        var files = Set<BlockingFile>()
        var volumeIDs = Set<String>()

        init(pid: Int32) {
            self.pid = pid
        }
    }

    func parse(_ output: Data, volumes: [MountedVolume], expectedPID: Int32? = nil) -> [BlockingProcess] {
        guard !volumes.isEmpty else {
            return []
        }

        let roots = volumes.map { (id: $0.id, path: $0.mountPath, prefix: $0.mountPath + "/") }
        var builders: [Int32: Builder] = [:]
        var current: Builder?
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
                let field = bytes[(key + 1)..<end]

                switch bytes[key] {
                case UInt8(ascii: "p"):
                    guard let pid = Int32(String(decoding: field, as: UTF8.self)) else {
                        if expectedPID != nil { return false }
                        current = nil
                        continue
                    }
                    if let expectedPID, pid != expectedPID || pendingName { return false }
                    if let existing = builders[pid] {
                        current = existing
                    } else {
                        let builder = Builder(pid: pid)
                        builders[pid] = builder
                        current = builder
                    }
                    currentDescriptor = ""
                    currentAccessMode = .unknown

                case UInt8(ascii: "c"):
                    current?.command = String(decoding: field, as: UTF8.self)

                case UInt8(ascii: "u"):
                    if let userID = UInt32(String(decoding: field, as: UTF8.self)) {
                        current?.userID = userID
                    }

                case UInt8(ascii: "f"):
                    if expectedPID != nil {
                        guard current != nil, !pendingName, !field.isEmpty else { return false }
                        pendingName = true
                    }
                    currentDescriptor = String(decoding: field, as: UTF8.self)
                    currentAccessMode = .unknown

                case UInt8(ascii: "a"):
                    if expectedPID != nil && !pendingName { return false }
                    currentAccessMode = field.count == 1 ? BlockingAccessMode(lsofByte: bytes[key + 1]) : .unknown

                case UInt8(ascii: "n"):
                    if expectedPID != nil && !pendingName { return false }
                    guard let current else { continue }
                    let value = String(decoding: field, as: UTF8.self)
                    for root in roots where value == root.path || value.hasPrefix(root.prefix) {
                        pendingName = false
                        current.files.insert(
                            BlockingFile(
                                path: value,
                                descriptor: currentDescriptor,
                                accessMode: currentAccessMode
                            )
                        )
                        if roots.count > 1 || current.volumeIDs.isEmpty {
                            current.volumeIDs.insert(root.id)
                        }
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
}
