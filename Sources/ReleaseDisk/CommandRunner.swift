import Darwin
import Foundation

private final class BoundedDataCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storedData = Data()
    private var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
    private var wasTruncated = false
    private var readFailed = false

    init(limit: Int) {
        self.limit = max(0, limit)
    }

    // Reuse one buffer per pipe, even after reaching the output cap. The
    // child must be able to finish writing before it can exit.
    func drain(from descriptor: Int32, nonblocking: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        return buffer.withUnsafeMutableBufferPointer { chunk in
            guard let bytes = chunk.baseAddress else { return false }
            // Bound each callback so cancellation and the other pipe can run
            // even if the tool writes continuously.
            for _ in 0..<(nonblocking ? 16 : 1) {
                let count = Darwin.read(descriptor, bytes, chunk.count)
                if count < 0 {
                    if errno == EINTR || errno == EAGAIN { return true }
                    readFailed = true
                    return false
                }
                if count == 0 { return false }
                let retained = min(count, limit - storedData.count)
                if retained > 0 { storedData.append(bytes, count: retained) }
                if count > retained { wasTruncated = true }
            }
            return true
        }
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

        let deadline = DispatchTime.now() + timeout
        let executableName = URL(fileURLWithPath: executable).lastPathComponent
        let outputReader = read(
            outputPipe.fileHandleForReading,
            into: outputCollector,
            group: readerGroup
        )
        let errorReader = read(
            errorPipe.fileHandleForReading,
            into: errorCollector,
            group: readerGroup
        )
        defer {
            outputReader.cancel()
            errorReader.cancel()
        }

        if terminationSemaphore.wait(timeout: deadline) == .timedOut {
            outputReader.cancel()
            errorReader.cancel()
            process.terminate()

            if terminationSemaphore.wait(timeout: .now() + 1) == .timedOut {
                _ = kill(process.processIdentifier, SIGKILL)
                _ = terminationSemaphore.wait(timeout: .now() + 1)
            }

            throw CommandRunnerError.timedOut(executableName)
        }

        // A child of the tool can keep a pipe open after the tool has exited.
        guard readerGroup.wait(timeout: deadline) == .success else {
            throw CommandRunnerError.timedOut(executableName)
        }

        guard process.terminationReason == .exit else {
            throw CommandRunnerError.failed(
                executable: executableName,
                exitCode: process.terminationStatus,
                detail: .incompleteScan
            )
        }

        let outputSnapshot = outputCollector.snapshot()
        let errorSnapshot = errorCollector.snapshot()
        let errorMessage = String(
            decoding: errorSnapshot.data,
            as: UTF8.self
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        if outputSnapshot.readFailed || errorSnapshot.readFailed {
            throw CommandRunnerError.failed(
                executable: executableName,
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

    private func read(
        _ file: FileHandle,
        into collector: BoundedDataCollector,
        group: DispatchGroup
    ) -> DispatchSourceRead {
        let descriptor = file.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        let nonblocking = flags >= 0 && fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0
        let source = DispatchSource.makeReadSource(
            fileDescriptor: descriptor,
            queue: .global(qos: .utility)
        )

        group.enter()
        source.setCancelHandler {
            try? file.close()
            group.leave()
        }
        source.setEventHandler { [weak source] in
            if !collector.drain(from: descriptor, nonblocking: nonblocking) { source?.cancel() }
        }
        source.resume()
        return source
    }
}
