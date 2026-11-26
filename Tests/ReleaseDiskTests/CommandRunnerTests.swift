import Foundation
import Darwin
import XCTest
@testable import ReleaseDisk

final class CommandRunnerTests: XCTestCase {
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
