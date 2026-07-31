import Darwin
import Foundation

private final class BoundedDataCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storedData = Data()
    private var wasTruncated = false
    private var readFailed = false

    init(limit: Int) {
        self.limit = limit
    }

    func consume(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }

        let remaining = max(0, limit - storedData.count)
        if remaining > 0 {
            storedData.append(data.prefix(remaining))
        }
        if data.count > remaining {
            wasTruncated = true
        }
    }

    func markReadFailed() {
        lock.lock()
        readFailed = true
        lock.unlock()
    }

    func snapshot() -> (data: Data, wasTruncated: Bool, readFailed: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (storedData, wasTruncated, readFailed)
    }
}

struct CommandOutput: Sendable {
    let standardOutput: Data
    let standardError: String
    let exitCode: Int32
    let outputWasTruncated: Bool
}

enum CommandFailureDetail: Equatable, Sendable {
    case noDetails
    case message(String)
    case readFailed
    case outputTooLarge
    case incompleteScan
}

enum CommandRunnerError: LocalizedError, Equatable, Sendable {
    case launchFailed(String)
    case timedOut(String)
    case failed(
        executable: String,
        exitCode: Int32,
        detail: CommandFailureDetail
    )

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            return "Couldn’t start a required system tool: \(message)"
        case .timedOut(let executable):
            return "The \(executable) scan timed out and was stopped."
        case .failed(let executable, let exitCode, let detail):
            let detailText: String
            switch detail {
            case .noDetails:
                detailText = "No additional error information"
            case .message(let message):
                detailText = message
            case .readFailed:
                detailText = "Couldn’t read the complete scan result."
            case .outputTooLarge:
                detailText = "The scan result was too large."
            case .incompleteScan:
                detailText = "The scan did not finish."
            }
            return "\(executable) failed (\(exitCode)): \(detailText)"
        }
    }
}

struct CommandRunner: Sendable {
    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 5,
        outputLimit: Int = 32 * 1_024 * 1_024
    ) throws -> CommandOutput {
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let outputCollector = BoundedDataCollector(limit: outputLimit)
        let errorCollector = BoundedDataCollector(limit: 1_024 * 1_024)
        let readerGroup = DispatchGroup()
        let terminationSemaphore = DispatchSemaphore(value: 0)

        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.terminationHandler = { _ in
            terminationSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            throw CommandRunnerError.launchFailed(error.localizedDescription)
        }

        readerGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                while let chunk = try outputPipe.fileHandleForReading.read(
                    upToCount: 64 * 1_024
                ), !chunk.isEmpty {
                    outputCollector.consume(chunk)
                }
            } catch {
                outputCollector.markReadFailed()
            }
            readerGroup.leave()
        }

        readerGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            do {
                while let chunk = try errorPipe.fileHandleForReading.read(
                    upToCount: 16 * 1_024
                ), !chunk.isEmpty {
                    errorCollector.consume(chunk)
                }
            } catch {
                errorCollector.markReadFailed()
            }
            readerGroup.leave()
        }

        let waitResult = terminationSemaphore.wait(
            timeout: .now() + timeout
        )

        if waitResult == .timedOut {
            process.terminate()

            if terminationSemaphore.wait(timeout: .now() + 1) == .timedOut {
                _ = kill(process.processIdentifier, SIGKILL)
                _ = terminationSemaphore.wait(timeout: .now() + 1)
            }

            readerGroup.wait()
            throw CommandRunnerError.timedOut(
                URL(fileURLWithPath: executable).lastPathComponent
            )
        }

        readerGroup.wait()

        let outputSnapshot = outputCollector.snapshot()
        let errorSnapshot = errorCollector.snapshot()
        let errorMessage = String(
            decoding: errorSnapshot.data,
            as: UTF8.self
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        if outputSnapshot.readFailed || errorSnapshot.readFailed {
            throw CommandRunnerError.failed(
                executable: URL(fileURLWithPath: executable).lastPathComponent,
                exitCode: process.terminationStatus,
                detail: .readFailed
            )
        }

        return CommandOutput(
            standardOutput: outputSnapshot.data,
            standardError: errorMessage,
            exitCode: process.terminationStatus,
            outputWasTruncated:
                outputSnapshot.wasTruncated || errorSnapshot.wasTruncated
        )
    }
}
