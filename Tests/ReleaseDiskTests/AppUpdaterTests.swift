import Foundation
import XCTest
@testable import ReleaseDisk

final class AppUpdaterTests: XCTestCase {
    func testCandidateHasNewVersionForExistingInstallations() throws {
        let infoURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: infoURL), format: nil)
        let values = try XCTUnwrap(info as? [String: Any])
        let version = try XCTUnwrap(values["CFBundleShortVersionString"] as? String)
        XCTAssertTrue(AppUpdater.isVersion(version, newerThan: "0.3.5"), "The public updater only sees a higher marketing version.")
        XCTAssertGreaterThan(Int(values["CFBundleVersion"] as? String ?? "") ?? 0, 10)
    }

    @MainActor
    func testWrongVersionZipIsNeverOffered() async throws {
        guard !AppDistribution.usesAppStoreUpdates else { return }
        let updater = try await check(installed: "0.3.5", file: "ReleaseDisk-v0.3.5.zip")
        XCTAssertEqual(updater.status, .failed(.invalidRelease))
        XCTAssertNil(updater.lastCheckedAt)
    }

    @MainActor
    func testMatchingZipIsOfferedToOldClients() async throws {
        let updater = try await check(installed: "0.3.5")
        if AppDistribution.usesAppStoreUpdates {
            XCTAssertEqual(updater.status, .idle)
        } else {
            XCTAssertEqual(updater.latestAvailableVersion, "0.4.0")
            XCTAssertNotNil(updater.lastCheckedAt)
        }
    }

    @MainActor
    func testLocalBuildCanUpgradeToSignedReleaseButCannotDowngrade() async throws {
        guard !AppDistribution.usesAppStoreUpdates else { return }
        let local = try await check(installed: "0.4.0", local: true)
        let stable = try await check(installed: "0.4.0")
        let ahead = try await check(installed: "0.4.1", local: true)
        XCTAssertEqual(local.latestAvailableVersion, "0.4.0")
        XCTAssertEqual(stable.status, .upToDate)
        XCTAssertEqual(ahead.status, .aheadOfRelease(version: "0.4.0"))
    }

    func testExchangePreservesBothCopiesAndCanRollBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let previous = dir.appendingPathComponent("Installed.app")
        let next = dir.appendingPathComponent("Staged.app")
        try FileManager.default.createDirectory(at: previous, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: previous.appendingPathComponent("version"))
        XCTAssertThrowsError(try UpdateInstaller.exchange(previous, next))
        try FileManager.default.createDirectory(at: next, withIntermediateDirectories: false)
        try Data("new".utf8).write(to: next.appendingPathComponent("version"))
        try UpdateInstaller.exchange(previous, next)
        XCTAssertEqual(try Data(contentsOf: previous.appendingPathComponent("version")), Data("new".utf8))
        try UpdateInstaller.exchange(previous, next)
        XCTAssertEqual(try Data(contentsOf: previous.appendingPathComponent("version")), Data("old".utf8))
    }

    func testVerifySignedArchiveWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["RELEASEDISK_TEST_SIGNED_ARCHIVE"] else {
            throw XCTSkip("Set RELEASEDISK_TEST_SIGNED_ARCHIVE to exercise a signed release.")
        }
        let archive = URL(fileURLWithPath: path)
        let version = archive.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "ReleaseDisk-v", with: "")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try UpdateInstaller.prepare(archive: archive, version: version, staging: dir)
        XCTAssertEqual(app.lastPathComponent, "ReleaseDisk.app")
        XCTAssertThrowsError(try UpdateInstaller.prepare(archive: archive, version: "99.0.0", staging: dir)) { error in
            XCTAssertEqual(error as? UpdateError, .invalidBundle)
        }

        // Change a sealed resource without changing the version or bundle ID.
        let icon = app.appendingPathComponent("Contents/Resources/WWTLogo.png")
        try Data("changed".utf8).write(to: icon)
        let tampered = dir.appendingPathComponent("tampered.zip")
        let pack = try CommandRunner().run(executable: "/usr/bin/ditto",
                                          arguments: ["-c", "-k", "--keepParent", app.path, tampered.path])
        XCTAssertEqual(pack.exitCode, 0)
        let extraction = dir.appendingPathComponent("tampered")
        XCTAssertThrowsError(try UpdateInstaller.prepare(archive: tampered, version: version, staging: extraction)) { error in
            XCTAssertEqual(error as? UpdateError, .invalidSignature)
        }
    }

    @MainActor
    private func check(installed: String, local: Bool = false, file: String = "ReleaseDisk-v0.4.0.zip") async throws -> AppUpdater {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReleaseFixtureProtocol.self]
        config.httpAdditionalHeaders = ["X-Fixture-Asset": file]
        let suite = "ReleaseDiskTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updater = AppUpdater(currentVersion: installed, isLocalBuild: local, session: URLSession(configuration: config), defaults: defaults)
        updater.checkForUpdates(force: true)
        if !AppDistribution.usesAppStoreUpdates {
            let deadline = ContinuousClock.now + .seconds(2)
            while (updater.isBusy || updater.status == .idle) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        return updater
    }
}

private final class ReleaseFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let file = request.value(forHTTPHeaderField: "X-Fixture-Asset") ?? "unknown"
        let base = "https://github.com/hkJerryLeung/ReleaseDisk/releases"
        let json = """
        {"tag_name":"v0.4.0","html_url":"\(base)/tag/v0.4.0","assets":[
          {"name":"\(file)","browser_download_url":"\(base)/download/v0.4.0/\(file)"}
        ]}
        """
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
