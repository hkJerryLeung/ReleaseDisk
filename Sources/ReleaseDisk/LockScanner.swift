import Foundation

struct LockScanner: Sendable {
    typealias RunLsof = @Sendable ([String], TimeInterval) throws -> CommandOutput

    private let runLsof: RunLsof
    private let parser = LsofParser()
    private let processInspector = ProcessInspector()

    init(runLsof: @escaping RunLsof = { arguments, timeout in
        try CommandRunner().run(executable: "/usr/sbin/lsof", arguments: arguments,
                                timeout: timeout, outputLimit: 32 * 1_024 * 1_024)
    }) {
        self.runLsof = runLsof
    }

    func scan(volumes: [MountedVolume], onlyPID: Int32? = nil) throws -> [BlockingProcess] {
        guard !volumes.isEmpty else {
            return []
        }

        var byPID: [Int32: BlockingProcess] = [:]
        var arguments = ["-nP", "-l", "-F0pcuRfan"]
        if let onlyPID {
            guard onlyPID > 1 else { throw POSIXError(.EINVAL) }
            // lsof combines selections with OR by default. Restrict this
            // process to the named filesystem and check one drive per call.
            arguments += ["-a", "-p", String(onlyPID)]
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 5

        for volume in volumes {
            let timeout = onlyPID == nil ? 5 : deadline - ProcessInfo.processInfo.systemUptime
            guard timeout > 0 else { throw CommandRunnerError.timedOut("lsof") }
            let output = try runLsof(arguments + ["+f", "--", volume.mountPath], timeout)

            if output.outputWasTruncated {
                throw CommandRunnerError.failed(
                    executable: "lsof",
                    exitCode: output.exitCode,
                    detail: .outputTooLarge
                )
            }

            if output.exitCode != 0 || (onlyPID != nil && !output.standardError.isEmpty) {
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

            let parsed = parser.parse(output.standardOutput, volumes: [volume], expectedPID: onlyPID)
            if let onlyPID, parsed.count != 1 || parsed.first?.pid != onlyPID {
                throw CommandRunnerError.failed(executable: "lsof", exitCode: output.exitCode, detail: .incompleteScan)
            }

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
            blocker.withIdentity(processInspector.identity(for: blocker.pid))
        }
        .sorted {
            let order = $0.command.localizedCaseInsensitiveCompare($1.command)
            return order == .orderedSame ? $0.pid < $1.pid : order == .orderedAscending
        }
    }
}
