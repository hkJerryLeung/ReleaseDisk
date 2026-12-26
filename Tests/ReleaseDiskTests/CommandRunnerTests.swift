import Foundation
import Darwin
import XCTest
@testable import ReleaseDisk

final class CommandRunnerTests: XCTestCase {
    func testBinaryOutputAtAndBeyondTheLimitIsDrainedWithoutMixingStderr() throws {
        let size = 4 * 1_024 * 1_024 + 5
        for limit in [0, 37, 65_536, size - 1, size, size + 1] {
            let output = try CommandRunner().run(
                executable: "/bin/sh",
                arguments: ["-c", "printf 'a\\000b'; /usr/bin/head -c 4194304 /dev/zero; printf 'xy'; printf ' warning\\n' >&2"],
                outputLimit: limit
            )
            var expected = Data([97, 0, 98])
            expected.append(Data(count: 4 * 1_024 * 1_024))
            expected.append(contentsOf: [120, 121])
            XCTAssertTrue(output.standardOutput == expected.prefix(limit))
            XCTAssertEqual(output.standardError, "warning")
            XCTAssertEqual(output.outputWasTruncated, size > limit)
            XCTAssertEqual(output.exitCode, 0)
        }
    }

    func testBothPipesCanExceedTheirBuffersAndFinishIndependently() throws {
        let output = try CommandRunner().run(
            executable: "/bin/sh",
            arguments: ["-c", "/usr/bin/head -c 1048577 /dev/zero >&2 & /usr/bin/head -c 2097153 /dev/zero; wait; exit 3"]
        )
        XCTAssertEqual(output.standardOutput.count, 2_097_153)
        XCTAssertEqual(output.standardError.utf8.count, 1_048_576)
        XCTAssertTrue(output.outputWasTruncated)
        XCTAssertEqual(output.exitCode, 3)
    }

    func testEmptyOutputAndExactStderrLimitAreNotTruncated() throws {
        let output = try CommandRunner().run(
            executable: "/bin/sh", arguments: ["-c", "/usr/bin/head -c 1048576 /dev/zero >&2"], outputLimit: 0
        )
        XCTAssertTrue(output.standardOutput.isEmpty)
        XCTAssertEqual(output.standardError.utf8.count, 1_048_576)
        XCTAssertFalse(output.outputWasTruncated)
    }

    func testPartialOutputDoesNotDelayTimeoutOrKeepTheNextCommandOpen() throws {
        let runner = CommandRunner()
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertThrowsError(try runner.run(
            executable: "/bin/sh", arguments: ["-c", "printf 'out'; printf 'err' >&2; exec /bin/sleep 4"],
            timeout: 0.2, outputLimit: 1
        )) { error in
            XCTAssertEqual(error as? CommandRunnerError, .timedOut("sh"))
        }
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2.5)
        let next = try runner.run(executable: "/bin/sh", arguments: ["-c", "printf 'next'; printf 'ok' >&2"])
        XCTAssertEqual(next.standardOutput, Data("next".utf8))
        XCTAssertEqual(next.standardError, "ok")
        XCTAssertFalse(next.outputWasTruncated)
    }

    func testOutputInheritedByChildDoesNotOutliveTimeout() {
        let start = ProcessInfo.processInfo.systemUptime

        XCTAssertThrowsError(try CommandRunner().run(
            executable: "/bin/sh",
            arguments: ["-c", "/bin/sleep 2 & exit 0"],
            timeout: 0.2
        )) { error in
            XCTAssertEqual(error as? CommandRunnerError, .timedOut("sh"))
        }

        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 1.5)
    }

    func testSignalExitIsIncompleteEvenWithoutOutput() {
        XCTAssertThrowsError(try CommandRunner().run(
            executable: "/bin/sh",
            arguments: ["-c", "kill -HUP $$"]
        )) { error in
            XCTAssertEqual(error as? CommandRunnerError, .failed(
                executable: "sh",
                exitCode: SIGHUP,
                detail: .incompleteScan
            ))
        }
    }
}
