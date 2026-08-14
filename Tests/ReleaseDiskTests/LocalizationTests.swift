import Foundation
import ImageIO
import XCTest
@testable import ReleaseDisk

final class LocalizationTests: XCTestCase {
    @MainActor
    func testNewAndInvalidPreferencesDefaultToEnglish() {
        let suiteName = "ReleaseDiskTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let newSettings = AppSettings(defaults: defaults)
        XCTAssertEqual(newSettings.language, .english)

        defaults.set(
            "unsupported-language",
            forKey: AppLanguage.defaultsKey
        )
        let invalidSettings = AppSettings(defaults: defaults)
        XCTAssertEqual(invalidSettings.language, .english)
    }

    func testEveryLanguageContainsEveryKeyAndMatchingPlaceholders() {
        let root = appBundleResources
        let english = Localizer(
            language: .english,
            resourceRoot: root
        )

        for language in AppLanguage.allCases {
            let localizer = Localizer(
                language: language,
                resourceRoot: root
            )

            for key in L10nKey.allCases {
                let value = localizer.string(key)
                XCTAssertNotEqual(
                    value,
                    key.rawValue,
                    "\(language.rawValue) is missing \(key.rawValue)"
                )
                XCTAssertEqual(
                    formatPlaceholders(in: value),
                    formatPlaceholders(in: english.string(key)),
                    "\(language.rawValue) has mismatched placeholders for \(key.rawValue)"
                )
            }
        }
    }

    func testAppDistributionDirectBuildAllowsTermination() {
        #if APP_STORE
        XCTAssertFalse(AppDistribution.allowsProcessTermination)
        XCTAssertTrue(AppDistribution.usesAppStoreUpdates)
        #else
        XCTAssertTrue(AppDistribution.allowsProcessTermination)
        XCTAssertFalse(AppDistribution.usesAppStoreUpdates)
        #endif
    }

    func testBrandAssetsAndWebsiteURLAreValid() {
        let logoURL = appBundleResources
            .appendingPathComponent("WWTLogo.png")
        let iconURL = projectRoot
            .appendingPathComponent("Resources/ReleaseDiskIcon.png")

        XCTAssertEqual(pixelSize(of: logoURL), PixelSize(width: 920, height: 208))
        XCTAssertEqual(pixelSize(of: iconURL), PixelSize(width: 1024, height: 1024))
        XCTAssertEqual(AppLinks.website.scheme, "https")
        XCTAssertEqual(AppLinks.website.host, "hkwwt.com")
        XCTAssertEqual(AppLinks.buyMeCoffee.scheme, "https")
        XCTAssertEqual(
            AppLinks.buyMeCoffee.host,
            "buymeacoffee.com"
        )
        XCTAssertEqual(AppLinks.buyMeCoffee.path, "/hkwwt")
    }

    func testAppUpdaterVersionComparison() {
        XCTAssertTrue(
            AppUpdater.isVersion("0.3.1", newerThan: "0.3.0")
        )
        XCTAssertTrue(
            AppUpdater.isVersion("v0.4.0", newerThan: "0.3.9")
        )
        XCTAssertFalse(
            AppUpdater.isVersion("0.3.0", newerThan: "0.3.0")
        )
        XCTAssertFalse(
            AppUpdater.isVersion("0.2.9", newerThan: "0.3.0")
        )
        XCTAssertEqual(
            AppUpdater.normalizedVersion("v0.3.0"),
            "0.3.0"
        )
        XCTAssertEqual(
            AppUpdater.releaseZipAssetName(for: "0.3.1"),
            "ReleaseDisk-v0.3.1.zip"
        )
        XCTAssertEqual(
            AppUpdater.releaseZipAssetName(for: "v0.3.1"),
            "ReleaseDisk-v0.3.1.zip"
        )
    }

    func testTerminationWarningsAndEnglishQuitCopyAreExplicit() {
        let root = appBundleResources
        let english = Localizer(
            language: .english,
            resourceRoot: root
        )

        XCTAssertEqual(english.string(.quitApp), "Quit")
        for language in AppLanguage.allCases {
            let localizer = Localizer(
                language: language,
                resourceRoot: root
            )
            XCTAssertTrue(
                localizer.string(.forceQuitConfirmBody)
                    .contains("SIGKILL")
            )
            XCTAssertTrue(
                localizer.string(.forceQuitAllConfirmBody)
                    .contains("SIGKILL")
            )
            XCTAssertTrue(
                localizer.string(.safeReleaseConfirmBody)
                    .contains("SIGTERM")
            )
            XCTAssertTrue(
                localizer.string(.safeReleaseConfirmBody)
                    .contains("SIGKILL")
            )
        }
    }

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private var appBundleResources: URL {
        projectRoot
            .appendingPathComponent("Resources/AppBundle")
    }

    private func formatPlaceholders(in value: String) -> [String] {
        let pattern = "%(?:[0-9]+\\$)?(?:ld|d|@)"
        guard let expression = try? NSRegularExpression(
            pattern: pattern
        ) else {
            return []
        }

        let range = NSRange(value.startIndex..., in: value)
        return expression.matches(in: value, range: range).compactMap {
            guard let swiftRange = Range($0.range, in: value) else {
                return nil
            }
            return String(value[swiftRange])
        }
    }

    private func pixelSize(of url: URL) -> PixelSize? {
        guard let source = CGImageSourceCreateWithURL(
            url as CFURL,
            nil
        ),
        let properties = CGImageSourceCopyPropertiesAtIndex(
            source,
            0,
            nil
        ) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            return nil
        }

        return PixelSize(width: width, height: height)
    }
}

private struct PixelSize: Equatable {
    let width: Int
    let height: Int
}
