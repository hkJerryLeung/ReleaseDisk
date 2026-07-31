import Foundation

struct LsofParser: Sendable {
    private struct Builder {
        var pid: Int32
        var command = ""
        var userID: UInt32 = 0
        var files = Set<BlockingFile>()
        var volumeIDs = Set<String>()
    }

    func parse(_ output: Data, volumes: [MountedVolume]) -> [BlockingProcess] {
        guard !volumes.isEmpty else {
            return []
        }

        var builders: [Int32: Builder] = [:]
        var currentPID: Int32?
        var currentDescriptor = ""
        var currentAccessMode = BlockingAccessMode.unknown

        for rawField in output.split(separator: 0, omittingEmptySubsequences: true) {
            var decoded = String(decoding: rawField, as: UTF8.self)
            while decoded.first == "\n" || decoded.first == "\r" {
                decoded.removeFirst()
            }

            guard let field = decoded.first else {
                continue
            }

            let value = String(decoded.dropFirst())

            switch field {
            case "p":
                guard let pid = Int32(value) else {
                    currentPID = nil
                    continue
                }
                currentPID = pid
                if builders[pid] == nil {
                    builders[pid] = Builder(pid: pid)
                }
                currentDescriptor = ""
                currentAccessMode = .unknown

            case "c":
                guard let pid = currentPID else { continue }
                builders[pid]?.command = value

            case "u":
                guard let pid = currentPID, let userID = UInt32(value) else { continue }
                builders[pid]?.userID = userID

            case "f":
                currentDescriptor = value
                currentAccessMode = .unknown

            case "a":
                currentAccessMode = BlockingAccessMode(lsofValue: value)

            case "n":
                guard let pid = currentPID else { continue }

                for volume in volumes where Self.path(value, isInside: volume.mountPath) {
                    builders[pid]?.files.insert(
                        BlockingFile(
                            path: value,
                            descriptor: currentDescriptor,
                            accessMode: currentAccessMode
                        )
                    )
                    builders[pid]?.volumeIDs.insert(volume.id)
                }

            default:
                continue
            }
        }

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
            if $0.command.localizedCaseInsensitiveCompare($1.command) == .orderedSame {
                return $0.pid < $1.pid
            }
            return $0.command.localizedCaseInsensitiveCompare($1.command) == .orderedAscending
        }
    }

    private static func path(_ candidate: String, isInside mountPath: String) -> Bool {
        candidate == mountPath || candidate.hasPrefix(mountPath + "/")
    }
}
