import AppKit
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case aheadOfRelease(version: String)
        case updateAvailable(version: String, downloadURL: URL, releaseURL: URL)
        case downloading
        case installing
        case failed(UpdateError)
    }

    private static let owner = "hkJerryLeung"
    private static let repo = "ReleaseDisk"
    private static let lastCheckKey = "releaseDisk.update.lastCheck"
    private static let minimumCheckInterval: TimeInterval = 60 * 60

    @Published private(set) var lastCheckedAt: Date?
    @Published private(set) var status: Status = .idle

    let currentVersion: String
    let currentBuild: String
    let isLocalBuild: Bool
    var versionWithBuild: String { "\(currentVersion) (\(currentBuild))" }
    static let releasesURL = URL(string: "https://github.com/hkJerryLeung/ReleaseDisk/releases/latest")!
    private let session: URLSession
    private let defaults: UserDefaults
    private var checkTask: Task<Void, Never>?

    init(
        currentVersion: String? = nil,
        currentBuild: String? = nil,
        isLocalBuild: Bool? = nil,
        session: URLSession = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.currentVersion =
            currentVersion
            ?? Bundle.main.object(
                forInfoDictionaryKey: "CFBundleShortVersionString"
            ) as? String
            ?? "0.0.0"
        self.currentBuild = currentBuild ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        self.isLocalBuild = isLocalBuild
            ?? (Bundle.main.object(forInfoDictionaryKey: "ReleaseDiskLocalBuild") as? Bool == true)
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
        status = .checking
        defaults.set(Date(), forKey: Self.lastCheckKey)
        checkTask = Task { [weak self] in
            await self?.performCheck()
        }
    }

    func primaryAction() {
        switch status {
        case .updateAvailable:
            startUpdate()
        case .failed, .idle, .upToDate, .aheadOfRelease:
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
        status = .downloading
        checkTask = Task { [weak self] in
            await self?.performUpdate(
                version: version,
                downloadURL: downloadURL,
                releaseURL: releaseURL
            )
        }
    }

    private func performCheck() async {
        do {
            let release = try await fetchLatestRelease()
            lastCheckedAt = Date()

            let comparison = Self.compareVersions(release.version, Self.normalizedVersion(currentVersion))
            if comparison == .orderedAscending {
                status = .aheadOfRelease(version: release.version)
            } else if comparison == .orderedSame && !isLocalBuild {
                status = .upToDate
            } else {
                status = .updateAvailable(
                    version: release.version,
                    downloadURL: release.downloadURL,
                    releaseURL: release.htmlURL
                )
            }
        } catch is CancellationError {
            if case .checking = status {
                status = .idle
            }
        } catch {
            status = .failed(error as? UpdateError ?? .other(error.localizedDescription))
        }
    }

    private func performUpdate(
        version: String,
        downloadURL: URL,
        releaseURL: URL
    ) async {
        do {
            let appURL = Bundle.main.bundleURL
            guard appURL.pathExtension == "app" else {
                NSWorkspace.shared.open(releaseURL)
                status = .updateAvailable(version: version, downloadURL: downloadURL, releaseURL: releaseURL)
                return
            }

            let (archive, response) = try await session.download(from: downloadURL)
            defer { try? FileManager.default.removeItem(at: archive) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw UpdateError.downloadFailed((response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            status = .installing
            try await UpdateInstaller.install(archive: archive, version: version, destination: appURL)
            NSApplication.shared.terminate(nil)
        } catch is CancellationError {
            status = .idle
        } catch {
            status = .failed(error as? UpdateError ?? .other(error.localizedDescription))
        }
    }

    private func fetchLatestRelease() async throws -> GitHubRelease {
        var request = URLRequest(
            url: Self.latestReleaseAPIURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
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
        let name = Self.releaseZipAssetName(for: version)
        let expected = "https://github.com/\(Self.owner)/\(Self.repo)/releases/download/v\(version)/\(name)"
        guard version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              let asset = decoded.assets.first(where: {
                  $0.name == name && $0.browserDownloadURL.absoluteString == expected
              })
        else {
            throw UpdateError.invalidRelease
        }
        return GitHubRelease(version: version, downloadURL: asset.browserDownloadURL, htmlURL: Self.releasesURL)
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
}

private struct GitHubRelease {
    let version: String
    let downloadURL: URL
    let htmlURL: URL
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let assets: [GitHubAssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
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

enum UpdateError: Error, Equatable {
    case checkFailed(Int)
    case downloadFailed(Int)
    case invalidRelease
    case invalidBundle
    case invalidSignature
    case installFailed

    case other(String)

    func localized(using localizer: Localizer) -> String {
        switch self {
        case .checkFailed(let code): return localizer.format(.checkFailed, code)
        case .downloadFailed(let code): return localizer.format(.downloadFailed, code)
        case .invalidRelease: return localizer.string(.invalidRelease)
        case .invalidBundle: return localizer.string(.invalidBundle)
        case .invalidSignature: return localizer.string(.invalidSignature)
        case .installFailed: return localizer.string(.installFailed)
        case .other(let message): return message
        }
    }
}
