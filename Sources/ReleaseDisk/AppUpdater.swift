import AppKit
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case updateAvailable(version: String, downloadURL: URL, releaseURL: URL)
        case downloading
        case installing
        case failed(String)
    }

    private static let owner = "hkJerryLeung"
    private static let repo = "ReleaseDisk"
    private static let lastCheckKey = "releaseDisk.update.lastCheck"
    private static let minimumCheckInterval: TimeInterval = 60 * 60

    @Published private(set) var status: Status = .idle

    let currentVersion: String
    private let session: URLSession
    private let defaults: UserDefaults
    private var checkTask: Task<Void, Never>?

    init(
        currentVersion: String? = nil,
        session: URLSession = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.currentVersion =
            currentVersion
            ?? Bundle.main.object(
                forInfoDictionaryKey: "CFBundleShortVersionString"
            ) as? String
            ?? "0.3.6"
        self.session = session
        self.defaults = defaults
    }

    var latestAvailableVersion: String? {
        if case .updateAvailable(let version, _, _) = status {
            return version
        }
        return nil
    }

    var isUpdateAvailable: Bool {
        latestAvailableVersion != nil
    }

    var isBusy: Bool {
        switch status {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    func checkForUpdates(force: Bool = false) {
        if AppDistribution.usesAppStoreUpdates {
            return
        }

        if isBusy {
            return
        }

        if !force,
           let lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(lastCheck) < Self.minimumCheckInterval,
           status != .idle
        {
            return
        }

        checkTask?.cancel()
        checkTask = Task { [weak self] in
            await self?.performCheck()
        }
    }

    func primaryAction() {
        switch status {
        case .updateAvailable:
            startUpdate()
        case .failed, .idle, .upToDate:
            checkForUpdates(force: true)
        case .checking, .downloading, .installing:
            break
        }
    }

    func startUpdate() {
        guard case .updateAvailable(
            let version,
            let downloadURL,
            let releaseURL
        ) = status else {
            return
        }

        checkTask?.cancel()
        checkTask = Task { [weak self] in
            await self?.performUpdate(
                version: version,
                downloadURL: downloadURL,
                releaseURL: releaseURL
            )
        }
    }

    private func performCheck() async {
        status = .checking

        do {
            let release = try await fetchLatestRelease()
            defaults.set(Date(), forKey: Self.lastCheckKey)

            if Self.isVersion(
                release.version,
                newerThan: currentVersion
            ) {
                status = .updateAvailable(
                    version: release.version,
                    downloadURL: release.downloadURL,
                    releaseURL: release.htmlURL
                )
            } else {
                status = .upToDate
            }
        } catch is CancellationError {
            if case .checking = status {
                status = .idle
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func performUpdate(
        version: String,
        downloadURL: URL,
        releaseURL: URL
    ) async {
        status = .downloading

        do {
            let appURL = Bundle.main.bundleURL
            guard appURL.pathExtension == "app" else {
                NSWorkspace.shared.open(releaseURL)
                status = .updateAvailable(
                    version: version,
                    downloadURL: downloadURL,
                    releaseURL: releaseURL
                )
                return
            }

            let workDir = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "ReleaseDisk-Update-\(UUID().uuidString)",
                    isDirectory: true
                )
            try FileManager.default.createDirectory(
                at: workDir,
                withIntermediateDirectories: true
            )

            let zipURL = workDir.appendingPathComponent(
                downloadURL.lastPathComponent
            )
            let (tempFile, response) = try await session.download(
                from: downloadURL
            )
            if let http = response as? HTTPURLResponse,
               !(200...299).contains(http.statusCode)
            {
                throw UpdateError.downloadFailed(http.statusCode)
            }
            _ = try? FileManager.default.removeItem(at: zipURL)
            try FileManager.default.moveItem(at: tempFile, to: zipURL)

            let extractDir = workDir.appendingPathComponent(
                "extracted",
                isDirectory: true
            )
            try FileManager.default.createDirectory(
                at: extractDir,
                withIntermediateDirectories: true
            )
            try await Task.detached {
                try Self.runProcess(
                    executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                    arguments: [
                        "-x",
                        "-k",
                        zipURL.path,
                        extractDir.path,
                    ]
                )
            }.value

            guard let replacement = Self.findAppBundle(in: extractDir)
            else {
                throw UpdateError.missingAppBundle
            }

            status = .installing
            try launchInstaller(
                replacementApp: replacement,
                destinationApp: appURL,
                cleanupDir: workDir
            )
            NSApplication.shared.terminate(nil)
        } catch is CancellationError {
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func fetchLatestRelease() async throws -> GitHubRelease {
        var request = URLRequest(url: Self.latestReleaseAPIURL)
        request.setValue(
            "application/vnd.github+json",
            forHTTPHeaderField: "Accept"
        )
        request.setValue(
            "ReleaseDisk/\(currentVersion)",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode)
        {
            throw UpdateError.checkFailed(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(
            GitHubReleaseDTO.self,
            from: data
        )
        let version = Self.normalizedVersion(decoded.tagName)
        guard let downloadURL = Self.preferredDownloadURL(
            in: decoded.assets,
            version: version
        ) else {
            throw UpdateError.checkFailed(404)
        }
        let htmlURL =
            decoded.htmlURL
            ?? URL(
                string:
                    "https://github.com/\(Self.owner)/\(Self.repo)/releases/latest"
            )!

        return GitHubRelease(
            version: version,
            downloadURL: downloadURL,
            htmlURL: htmlURL
        )
    }

    private static var latestReleaseAPIURL: URL {
        URL(
            string:
                "https://api.github.com/repos/\(owner)/\(repo)/releases/latest"
        )!
    }

    nonisolated static func releaseZipAssetName(
        for version: String
    ) -> String {
        "ReleaseDisk-v\(normalizedVersion(version)).zip"
    }

    private nonisolated static func preferredDownloadURL(
        in assets: [GitHubAssetDTO],
        version: String
    ) -> URL? {
        let preferredName = releaseZipAssetName(for: version)
        if let exact = assets.first(where: { $0.name == preferredName }) {
            return exact.browserDownloadURL
        }

        let versioned = assets.first { asset in
            let name = asset.name.lowercased()
            return name.hasPrefix("releasedisk-v") && name.hasSuffix(".zip")
        }
        if let versioned {
            return versioned.browserDownloadURL
        }

        return assets.first {
            $0.name.lowercased() == "releasedisk.zip"
        }?.browserDownloadURL
    }

    nonisolated static func normalizedVersion(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("v") {
            value.removeFirst()
        }
        return value
    }

    nonisolated static func isVersion(
        _ candidate: String,
        newerThan current: String
    ) -> Bool {
        compareVersions(
            normalizedVersion(candidate),
            normalizedVersion(current)
        ) == .orderedDescending
    }

    nonisolated static func compareVersions(
        _ lhs: String,
        _ rhs: String
    ) -> ComparisonResult {
        let left = versionComponents(lhs)
        let right = versionComponents(rhs)
        let count = max(left.count, right.count)

        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r {
                return l > r ? .orderedDescending : .orderedAscending
            }
        }
        return .orderedSame
    }

    private nonisolated static func versionComponents(
        _ version: String
    ) -> [Int] {
        version.split(separator: ".").map { part in
            let digits = part.prefix { $0.isNumber }
            return Int(digits) ?? 0
        }
    }

    private nonisolated static func findAppBundle(
        in directory: URL
    ) -> URL? {
        let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        while let item = enumerator?.nextObject() as? URL {
            if item.lastPathComponent == "ReleaseDisk.app" {
                return item
            }
        }
        return nil
    }

    private func launchInstaller(
        replacementApp: URL,
        destinationApp: URL,
        cleanupDir: URL
    ) throws {
        let scriptURL = cleanupDir.appendingPathComponent(
            "install-update.sh"
        )
        let script = """
            #!/bin/bash
            set -euo pipefail
            APP_PID="$1"
            SRC="$2"
            DST="$3"
            CLEANUP="$4"
            while kill -0 "$APP_PID" 2>/dev/null; do
              sleep 0.1
            done
            sleep 0.4
            rm -rf "$DST"
            /usr/bin/ditto "$SRC" "$DST"
            /usr/bin/open "$DST"
            rm -rf "$CLEANUP"
            """
        try script.write(
            to: scriptURL,
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: scriptURL.path
        )

        let process = Process()
        process.executableURL = scriptURL
        process.arguments = [
            String(ProcessInfo.processInfo.processIdentifier),
            replacementApp.path,
            destinationApp.path,
            cleanupDir.path,
        ]
        try process.run()
    }

    private nonisolated static func runProcess(
        executable: URL,
        arguments: [String]
    ) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let detail =
                String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw UpdateError.unpackFailed(detail ?? "Unknown error")
        }
    }
}

private struct GitHubRelease {
    let version: String
    let downloadURL: URL
    let htmlURL: URL
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let htmlURL: URL?
    let assets: [GitHubAssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case assets
    }
}

private struct GitHubAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

private enum UpdateError: LocalizedError {
    case checkFailed(Int)
    case downloadFailed(Int)
    case missingAppBundle
    case unpackFailed(String)

    var errorDescription: String? {
        switch self {
        case .checkFailed(let code):
            return "GitHub check failed (\(code))"
        case .downloadFailed(let code):
            return "Download failed (\(code))"
        case .missingAppBundle:
            return "Update archive did not contain ReleaseDisk.app"
        case .unpackFailed(let detail):
            return "Couldn’t unpack update: \(detail)"
        }
    }
}
