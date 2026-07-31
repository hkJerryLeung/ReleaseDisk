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
            HStack(spacing: 8) {
                WWTLogoView(height: 14)
                Rectangle()
                    .fill(WWTTheme.borderStrong)
                    .frame(width: 1, height: 14)
                Text("hkwwt.com")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .fixedSize(horizontal: true, vertical: false)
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
            HStack(spacing: 7) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WWTTheme.warning)
                Text(localizer.string(.buyMeCoffee))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(WWTButtonStyle(kind: .glass, compact: true))
        .help(localizer.string(.buyMeCoffeeAccessibility))
        .accessibilityLabel(
            localizer.string(.buyMeCoffeeAccessibility)
        )
    }
}
