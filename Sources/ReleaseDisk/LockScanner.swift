import Foundation

struct LockScanner: Sendable {
    private let runner = CommandRunner()
    private let parser = LsofParser()
    private let processInspector = ProcessInspector()

    func scan(volumes: [MountedVolume]) throws -> [BlockingProcess] {
        guard !volumes.isEmpty else {
            return []
        }

        var byPID: [Int32: BlockingProcess] = [:]

        for volume in volumes {
            let output = try runner.run(
                executable: "/usr/sbin/lsof",
                arguments: [
                    "-nP",
                    "-l",
                    "-F0pcuRfan",
                    "+f",
                    "--",
                    volume.mountPath
                ],
                timeout: 5,
                outputLimit: 32 * 1_024 * 1_024
            )

            if output.outputWasTruncated {
                throw CommandRunnerError.failed(
                    executable: "lsof",
                    exitCode: output.exitCode,
                    detail: .outputTooLarge
                )
            }

            if output.exitCode != 0 {
                if output.exitCode == 1,
                   output.standardOutput.isEmpty,
                   output.standardError.isEmpty
                {
                    continue
                }

                throw CommandRunnerError.failed(
                    executable: "lsof",
                    exitCode: output.exitCode,
                    detail: output.standardError.isEmpty
                        ? .incompleteScan
                        : .message(output.standardError)
                )
            }

            let parsed = parser.parse(output.standardOutput, volumes: [volume])

            for blocker in parsed {
                if let existing = byPID[blocker.pid] {
                    let files = Set(existing.files).union(blocker.files)
                    let volumeIDs = existing.volumeIDs.union(blocker.volumeIDs)
                    byPID[blocker.pid] = BlockingProcess(
                        pid: existing.pid,
                        command: existing.command,
                        userID: existing.userID,
                        files: files.sorted {
                            if $0.path == $1.path {
                                return $0.descriptor < $1.descriptor
                            }
                            return $0.path < $1.path
                        },
                        volumeIDs: volumeIDs,
                        identity: existing.identity
                    )
                } else {
                    byPID[blocker.pid] = blocker
                }
            }
        }

        return byPID.values.map { blocker in
            BlockingProcess(
                pid: blocker.pid,
                command: blocker.command,
                userID: blocker.userID,
                files: blocker.files,
                volumeIDs: blocker.volumeIDs,
                identity: processInspector.identity(for: blocker.pid)
            )
        }
        .sorted {
            if $0.command.localizedCaseInsensitiveCompare($1.command) == .orderedSame {
                return $0.pid < $1.pid
            }
            return $0.command.localizedCaseInsensitiveCompare($1.command) == .orderedAscending
        }
    }
}
