import SwiftUI

@main
struct ReleaseDiskApp: App {
    @StateObject private var monitor = DriveMonitor()
    @StateObject private var settings = AppSettings()
    @StateObject private var updater = AppUpdater()

    var body: some Scene {
        MenuBarExtra {
            ReleaseDiskView(
                monitor: monitor,
                settings: settings,
                updater: updater
            )
        } label: {
            // Menu bar icon stays fixed; never switch to scanning/refresh glyphs.
            Image(systemName: "externaldrive.badge.exclamationmark")
                .accessibilityLabel(menuAccessibilityLabel)
        }
        .menuBarExtraStyle(.window)
        .windowResizability(.contentSize)

        Window(
            Text(settings.localizer.string(.settingsTitle)),
            id: "settings"
        ) {
            SettingsView(
                settings: settings,
                updater: updater
            )
        }
        .windowResizability(.contentSize)
    }

    private var menuAccessibilityLabel: String {
        let localizer = settings.localizer

        if monitor.isScanning {
            return localizer.string(.menuScanning)
        }
        guard monitor.snapshot != nil else {
            return localizer.string(.menuUnknown)
        }
        guard monitor.totalBlockerCount > 0 else {
            return localizer.string(.menuNoBlockers)
        }
        return localizer.format(
            .menuBlockerCount,
            monitor.totalBlockerCount
        )
    }
}
