# ReleaseDisk

![ReleaseDisk screenshot](docs/assets/release-disk-screenshot.png)

ReleaseDisk is a native macOS menu-bar utility that shows which processes are keeping an external drive busy. It helps you inspect the blocker, request a normal stop, and then eject the drive safely in Finder.

[Download the latest build](https://github.com/hkJerryLeung/ReleaseDisk/releases/latest/download/ReleaseDisk-v0.3.4.zip) · [Release notes](https://github.com/hkJerryLeung/ReleaseDisk/releases/latest) · [Product page](https://hkwwt.com/apps/release-disk)

> The source code is public under the MIT License. The current binary is an Apple Silicon preview (v0.3.4): ad-hoc signed and not Apple-notarized.

## Why it exists

External SSDs and HDDs can refuse to eject without telling you which app, terminal, working directory, or background process is still using them. ReleaseDisk makes that hidden state visible without adding a root helper, telemetry, or a force-eject shortcut.

## What it does

- Lists compatible mounted external SSDs and HDDs.
- Uses the macOS `lsof` command to identify user-level blockers.
- Shows the process name, PID, relevant path, and possible write activity.
- Sends `SIGTERM` when you choose **Stop**.
- Uses the stricter **Safe Release** revalidation path when **Stop** is used on the current user's built-in Finder with read-only handles.
- Sends `SIGKILL` only after confirmation when you choose **Force Quit** or **Kill All**.
- Revalidates the drive, PID, process start time, user ID, and executable path before signalling.
- Shows **Stop** and **Force Quit** for every detected item, including Apple and macOS processes, and attempts the requested signal after identity revalidation.
- Keeps ReleaseDisk itself, PID 1, and processes whose identity cannot be verified out of termination attempts.
- Reports macOS permission failures when the current account cannot signal a root, other-user, SIP-protected, or otherwise restricted process.
- Rescans after mount, unmount, and rename events.
- Supports English, Traditional Chinese (Hong Kong), Simplified Chinese, and Japanese.
- Offers an Open at Login preference in Settings.
- Checks GitHub Releases for updates from inside the app.
- Runs locally with no telemetry.

## Safety first

ReleaseDisk only requests process termination with the permissions of the current account. An empty list does **not** mean that pulling the cable is safe.

1. Save your work.
2. Use **Stop** before **Force Quit**.
3. Wait for the process list to refresh.
4. Eject the drive normally in Finder.
5. Unplug only after macOS confirms the drive has been ejected.

`SIGKILL` gives a process no chance to save or clean up. Unsaved work can be lost and a file being written can be damaged.

## Download and install

The release archive requires:

- macOS 13 or later
- Apple Silicon

Download [ReleaseDisk-v0.3.4.zip](https://github.com/hkJerryLeung/ReleaseDisk/releases/latest/download/ReleaseDisk-v0.3.4.zip), unzip it, and move `ReleaseDisk.app` to `/Applications`.

Because the preview is not Apple-notarized, macOS may block the first launch. Right-click the app and choose **Open**, or allow it in **System Settings → Privacy & Security** after reviewing this repository and the release checksum.

ReleaseDisk appears in the menu bar and does not add a Dock icon.

## Build from source

Requirements: macOS 13 or later and Xcode Command Line Tools.

```bash
git clone https://github.com/hkJerryLeung/ReleaseDisk.git
cd ReleaseDisk
./scripts/verify.sh
```

To build the app without running the full verification suite:

```bash
./scripts/build-app.sh release
```

The app bundle is written to `dist/ReleaseDisk.app`.

## Technical notes

- Swift Package Manager
- SwiftUI and AppKit
- Local process inspection through `/usr/sbin/lsof`
- No administrator, root, or Accessibility permission
- No `killall`, `pkill`, name-based termination, or force eject
- Ad-hoc code signing in the current public build

## Privacy

ReleaseDisk does not read file contents or send drive and process data anywhere. The website and support buttons open their URLs in your default browser only when clicked. Update checks contact GitHub Releases only when you request them or the app performs a scheduled check.

## Support

If ReleaseDisk saves you time, you can [buy WWT a coffee](https://buymeacoffee.com/hkwwt).

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and report security concerns according to [SECURITY.md](SECURITY.md).

## License

MIT — see [LICENSE](LICENSE).
