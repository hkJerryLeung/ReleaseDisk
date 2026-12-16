import AppKit
import Darwin
import Foundation

enum UpdateInstaller {
    // Only accept direct releases signed by ReleaseDisk’s Developer ID team.
    private static let requirement = """
    anchor apple generic and identifier "com.wwt.ReleaseDisk" and
    certificate leaf[subject.OU] = "DG5D2F93WX" and
    certificate leaf[field.1.2.840.113635.100.6.1.13] exists
    """

    static func install(archive: URL, version: String, destination: URL) async throws {
        let files = FileManager.default
        guard files.isWritableFile(atPath: destination.deletingLastPathComponent().path),
              !destination.path.contains("/AppTranslocation/") else {
            throw UpdateError.installFailed
        }
        // Stage on the same filesystem so exchanging the bundles is atomic.
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: destination, create: true)
        var keepBackup = false
        defer { if !keepBackup { try? files.removeItem(at: staging) } }

        let candidate = try prepare(archive: archive, version: version, staging: staging)
        try exchange(candidate, destination)
        do {
            try await relaunch(destination)
        } catch {
            // Leave the old copy in place if the replacement cannot be launched.
            keepBackup = true
            try exchange(candidate, destination)
            keepBackup = false
            throw error
        }
    }

    static func prepare(archive: URL, version: String, staging: URL) throws -> URL {
        let runner = CommandRunner()
        let unpack = try runner.run(executable: "/usr/bin/ditto",
                                    arguments: ["-x", "-k", archive.path, staging.path], timeout: 30)
        let app = staging.appendingPathComponent("ReleaseDisk.app", isDirectory: true)
        guard unpack.exitCode == 0,
              try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let bundle = Bundle(url: app),
              bundle.bundleIdentifier == "com.wwt.ReleaseDisk",
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version,
              bundle.infoDictionary?["CFBundleExecutable"] as? String == "ReleaseDisk",
              bundle.infoDictionary?["ReleaseDiskLocalBuild"] as? Bool != true else {
            throw UpdateError.invalidBundle
        }
        let verification = try runner.run(
            executable: "/usr/bin/codesign",
            arguments: ["--verify", "--strict", "--deep", "-R=\(requirement)", app.path],
            timeout: 30
        )
        guard verification.exitCode == 0 else { throw UpdateError.invalidSignature }
        return app
    }

    static func exchange(_ first: URL, _ second: URL) throws {
        guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    @MainActor
    private static func relaunch(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let application = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw UpdateError.installFailed
        }
    }
}
