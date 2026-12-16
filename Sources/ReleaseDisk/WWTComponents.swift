import AppKit
import SwiftUI

enum AppLinks {
    static let website = URL(string: "https://hkwwt.com/")!
    static let buyMeCoffee = URL(
        string: "https://buymeacoffee.com/hkwwt"
    )!

    @MainActor
    static func openWebsite() {
        NSWorkspace.shared.open(website)
    }

    @MainActor
    static func openBuyMeCoffee() {
        NSWorkspace.shared.open(buyMeCoffee)
    }
}

struct WWTLogoView: View {
    let height: CGFloat

    private static let image: NSImage? = {
        guard let url = Bundle.main.url(
            forResource: "WWTLogo",
            withExtension: "png"
        ) else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: height * 4.42, height: height)
            } else {
                HStack(spacing: 0) {
                    Text("what’s that")
                        .font(.system(size: height, weight: .light))
                        .tracking(height * 0.04)
                        .foregroundStyle(
                            WWTTheme.textPrimary.opacity(0.92)
                        )
                    Text(".")
                        .font(.system(size: height, weight: .bold))
                        .foregroundStyle(WWTTheme.accentPrimary)
                }
                .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

struct WWTWebsiteButton: View {
    let localizer: Localizer

    var body: some View {
        Button {
            AppLinks.openWebsite()
        } label: {
            WWTLogoView(height: 14)
        }
        .buttonStyle(WWTButtonStyle(kind: .glass, compact: true))
        .help(localizer.string(.visitWebsite))
        .accessibilityLabel(
            localizer.string(.websiteAccessibility)
        )
    }
}

struct WWTBuyMeCoffeeButton: View {
    let localizer: Localizer

    var body: some View {
        Button {
            AppLinks.openBuyMeCoffee()
        } label: {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WWTTheme.warning)
        }
        .buttonStyle(WWTIconButtonStyle())
        .help(localizer.string(.buyMeCoffeeAccessibility))
        .accessibilityLabel(
            localizer.string(.buyMeCoffeeAccessibility)
        )
    }
}

struct WWTVersionButton: View {
    @ObservedObject var updater: AppUpdater
    let localizer: Localizer
    let openSettings: () -> Void

    private var statusIcon: (symbol: String, color: Color) {
        switch updater.status {
        case .failed: return ("exclamationmark.triangle.fill", WWTTheme.danger)
        case .upToDate: return ("checkmark.circle.fill", WWTTheme.success)
        case .updateAvailable: return ("arrow.down.circle.fill", WWTTheme.warning)
        default: return ("tag.fill", WWTTheme.textSecondary)
        }
    }

    var body: some View {
        Button {
            if case .failed = updater.status {
                openSettings()
            } else if !AppDistribution.usesAppStoreUpdates {
                updater.primaryAction()
            }
        } label: {
            HStack(spacing: 7) {
                ZStack {
                    if updater.isBusy {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(WWTTheme.textSecondary)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: statusIcon.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(statusIcon.color)
                    }
                }
                .frame(width: 12, height: 12)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(WWTButtonStyle(kind: .glass, compact: true))
        .disabled(AppDistribution.usesAppStoreUpdates || updater.isBusy)
        .help(helpText)
        .accessibilityLabel(accessibilityText)
    }

    private var title: String {
        switch updater.status {
        case .failed:
            return localizer.string(.updateTitle) + " · " + localizer.string(.settings)
        case .updateAvailable(let version, _, _):
            return localizer.format(.versionButtonUpdate, version)
        case .checking:
            return localizer.string(.versionButtonChecking)
        case .downloading:
            return localizer.string(.versionButtonDownloading)
        case .installing:
            return localizer.string(.versionButtonInstalling)
        default:
            return localizer.format(.versionButton, updater.currentVersion)
                + (updater.isLocalBuild ? " · " + localizer.string(.localBuild) : "")
        }
    }

    private var helpText: String {
        switch updater.status {
        case .failed(let error):
            return localizer.format(.updateFailed, error.localized(using: localizer))
        case .aheadOfRelease(let version):
            return localizer.format(.updateAhead, version)
        case .upToDate:
            return localizer.string(.updateUpToDate)
        case .checking:
            return localizer.string(.updateChecking)
        case .downloading:
            return localizer.string(.updateDownloading)
        case .installing:
            return localizer.string(.updateInstalling)
        case .updateAvailable(let version, _, _):
            return localizer.format(
                .versionUpdateAccessibility,
                version
            )
        default:
            return localizer.format(
                .versionAccessibility,
                updater.currentVersion
            )
        }
    }

    private var accessibilityText: String {
        helpText
    }
}
