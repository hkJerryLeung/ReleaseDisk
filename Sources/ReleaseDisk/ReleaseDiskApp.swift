import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class ReleaseDiskApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let menuBarSystemImage = "externaldrive.badge.exclamationmark"

    private let monitor = DriveMonitor()
    private let settings = AppSettings()
    private let updater = AppUpdater()
    private var statusItem: NSStatusItem?
    private var statusUpdates: AnyCancellable?
    private var panel: ReleaseDiskPanel?
    private var settingsWindow: NSWindow?

    static func main() {
        let application = NSApplication.shared
        let delegate = ReleaseDiskApp()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.checkForUpdates()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        guard let button = item.button else { return }

        let image = NSImage(systemSymbolName: Self.menuBarSystemImage, accessibilityDescription: nil)
        image?.isTemplate = true
        button.image = image
        button.target = self
        button.action = #selector(togglePanel(_:))
        button.setAccessibilityLabel(menuAccessibilityLabel)
        button.toolTip = menuAccessibilityLabel

        statusUpdates = monitor.objectWillChange
            .merge(with: settings.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                self.statusItem?.button?.setAccessibilityLabel(self.menuAccessibilityLabel)
                self.statusItem?.button?.toolTip = self.menuAccessibilityLabel
                self.settingsWindow?.title = self.settings.localizer.string(.settingsTitle)
            }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.makeKeyAndOrderFront(nil)
        } else if let panel {
            panel.makeKeyAndOrderFront(nil)
        } else {
            showPanel()
        }
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        panel?.close()
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === panel {
            panel = nil
        }
    }

    @objc private func togglePanel(_ sender: NSStatusBarButton) {
        if let panel {
            panel.close()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = statusItem?.button,
              let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }

        monitor.refresh()
        updater.checkForUpdates()
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = PanelSizing.openingFrame(
            for: CGSize(width: settings.panelWidth, height: settings.panelHeight),
            under: anchor,
            on: screen.visibleFrame
        )
        let panel = ReleaseDiskPanel(
            frame: frame,
            content: ReleaseDiskView(monitor: monitor, settings: settings, updater: updater) { [weak self] in
                self?.showSettings()
            }
        )
        panel.delegate = self
        self.panel = panel
        activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func showSettings() {
        updater.checkForUpdates()
        panel?.close()
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(settings: settings, updater: updater))
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable]
            window.title = settings.localizer.string(.settingsTitle)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func activate() {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private var menuAccessibilityLabel: String {
        let localizer = settings.localizer
        if monitor.isScanning {
            return localizer.string(.menuScanning)
        }
        guard let snapshot = monitor.snapshot, snapshot.scanFailures.isEmpty else {
            return localizer.string(.menuUnknown)
        }
        guard monitor.totalBlockerCount > 0 else {
            return localizer.string(.menuNoBlockers)
        }
        return localizer.format(.menuBlockerCount, monitor.totalBlockerCount)
    }
}

final class ReleaseDiskPanel: NSWindow {
    init<Content: View>(frame: CGRect, content: Content) {
        super.init(contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = "ReleaseDisk"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        isReleasedWhenClosed = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let hostingView = NSHostingView(rootView: content.ignoresSafeArea())
        // The panel frame supplies the size. SwiftUI lays out its contents within it.
        hostingView.sizingOptions = []
        contentView = hostingView
        contentMinSize = CGSize(width: min(frame.width, PanelSizing.minimumWidth),
                                height: min(frame.height, PanelSizing.minimumHeight))
        setFrame(frame, display: false)
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}
