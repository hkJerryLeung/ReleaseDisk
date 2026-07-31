import SwiftUI

@main
struct ReleaseDiskApp: App {
    @StateObject private var monitor = DriveMonitor()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        MenuBarExtra {
            ReleaseDiskView(
                monitor: monitor,
                settings: settings
            )
        } label: {
            Image(systemName: monitor.menuBarSystemImage)
                .accessibilityLabel(menuAccessibilityLabel)
        }
        .menuBarExtraStyle(.window)

        Window(
            Text(settings.localizer.string(.settingsTitle)),
            id: "settings"
        ) {
            SettingsView(settings: settings)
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
