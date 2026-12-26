# ReleaseDisk

![ReleaseDisk screenshot](docs/assets/release-disk-screenshot.png)

ReleaseDisk is a native macOS menu-bar utility that shows which processes are keeping an external drive busy. Inspect open files, request a normal stop and ask macOS to eject the drive.

[Downloads and release notes](https://github.com/hkJerryLeung/ReleaseDisk/releases/latest) · [Product page](https://hkwwt.com/apps/release-disk)

> The source code is public under the MIT License. The public download is for Apple Silicon. The source tree may include changes that have not shipped yet.

## Why it exists

External SSDs and HDDs can refuse to eject without telling you which app, terminal, working directory, or background process is still using them. ReleaseDisk makes that hidden state visible without adding a root helper, telemetry, or a force-eject shortcut.

## What it does

- Lists external drives in a resizable grid. **In use** and **May write** filter the list by drive.
- Shows ready drives while an empty panel waits for a slower disk. Counts in the panel cover the visible results until scanning finishes. Previously scanned cards stay in place during a refresh.
- Distinguishes drives with the same name by device identifier. If macOS reuses a mount point for different media, the previous drive’s expanded details close.
- Click a drive to inspect its processes. Right-click a file path to copy it or reveal the file in Finder.
- Click the eject icon to request a normal eject from macOS. An unsuccessful attempt opens the details and rescans.
- Uses the macOS `lsof` command to identify user-level blockers.
- Shows the process name, PID, relevant path, and possible write activity.
- Sends `SIGTERM` when you choose **Stop**. If a process gains write access between the displayed scan and the final check, ReleaseDisk cancels the request so you can review it again.
- Asks before relaunching Finder with **Safe Release**. Rechecks Finder on all detected external drives and cancels if any handle cannot be verified as read-only. The selected drive must still be present and in use.
- Sends `SIGKILL` only after confirmation when you choose **Force Quit** or **More actions → Force Quit All**.
- Revalidates the mount path, device ID, volume UUID where available, PID, process start time, user ID, and executable path before signalling.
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
4. Click the eject icon in ReleaseDisk or eject the drive in Finder.
5. Unplug only after macOS confirms the drive has been ejected.

`SIGKILL` gives a process no chance to save or clean up. Unsaved work can be lost and a file being written can be damaged.

## Download and install

The release archive requires:

- macOS 13 or later
- Apple Silicon

Download the DMG from [the latest stable release](https://github.com/hkJerryLeung/ReleaseDisk/releases/latest), open it, and drag `ReleaseDisk.app` to `/Applications`.

ReleaseDisk appears in the menu bar and does not add a Dock icon. Gatekeeper should accept the notarized Developer ID build.

### Checking your version

Open **Settings → Updates** to compare your installed version and build number with the public release. Select **Check for Updates** to refresh the result. Direct builds check at launch and when opening the panel or settings, with an hour between automatic checks.

The updater reads the latest published stable GitHub release. Branch commits, drafts and changes to the build number alone do not trigger an upgrade. A local test build can switch to an official release with the same version number. Direct updates require the exact versioned ZIP and check the app version, bundle identifier and Developer ID signature before replacing the running app.

## Build from source

Building requires macOS 13 or later and a Swift 6 toolchain. Install full Xcode for XCTest and Apple notarization.

```bash
git clone https://github.com/hkJerryLeung/ReleaseDisk.git
cd ReleaseDisk
./scripts/verify.sh
```

To exercise real working-directory locks, mount a disposable disk image and run the following command with its mount point. The tests start a separate sleep process for each case and target only that child. They leave the volume mounted.

```bash
RELEASEDISK_TEST_VOLUME="/Volumes/Test Drive" swift test --filter LiveLockIntegrationTests
```

To build the app without running the full verification suite:

```bash
./scripts/build-app.sh release
```

To build the Mac App Store inspect-only edition:

```bash
./scripts/build-app.sh release mas
./scripts/package-mas.sh
```

That build is sandboxed: it lists blockers and can try to eject a drive, but it does not Stop or Force Quit processes. Updates come from the App Store.

Direct builds write `dist/ReleaseDisk.app`. Mac App Store builds write `dist/mas/ReleaseDisk.app`.

To install locally, run `./scripts/install-local.sh`. The script verifies the staged bundle and backs up the previous application in `dist/Backups/`.

### Packaging a public update

1. Increase both version fields in `Resources/Info.plist`. The short version must exceed the latest public tag.
2. Run `./scripts/verify.sh`. Set `RELEASEDISK_CAPTURE_SNAPSHOTS=samples` for synthetic UI checks or `RELEASEDISK_CAPTURE_SNAPSHOTS=1` to include a live drive scan. The tests print a unique private output folder under the user temporary directory or an existing `RELEASEDISK_SNAPSHOT_DIR`. Use only sample grid captures in public documentation.
3. On the signing Mac, run `./scripts/package-release.sh` with the team's Developer ID Application identity and the `ReleaseDisk` notarytool profile available. Set `NOTARY_PROFILE` to use another configured profile. Packaging stops if the signing or notarization checks fail.
4. Test the signed ZIP with `RELEASEDISK_TEST_SIGNED_ARCHIVE="$PWD/dist/ReleaseDisk-vX.Y.Z.zip" ./scripts/verify.sh`, substituting the version. Publish the DMG, versioned ZIP and `SHA256SUMS` on a stable release tagged `vX.Y.Z`. Verify the public latest endpoint and test an upgrade from the previous version.

## Technical notes

- Swift Package Manager
- SwiftUI and AppKit
- Disk Arbitration and IOKit for local metadata, with up to three simultaneous `/usr/sbin/lsof` inspections and one retry for a failed scan
- No administrator, root, or Accessibility permission
- No `killall`, `pkill`, name-based termination, or force eject
- Developer ID code signing, Hardened Runtime, and Apple notarization in the current public build
- Optional Mac App Store build (`./scripts/build-app.sh release mas`) with App Sandbox and no process termination

## Privacy

ReleaseDisk does not read file contents or send drive and process data anywhere. The website and support buttons open their URLs in your default browser only when clicked. Update checks contact GitHub Releases only when you request them or the app performs a scheduled check.

## Support

If ReleaseDisk saves you time, you can [buy WWT a coffee](https://buymeacoffee.com/hkwwt).

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and report security concerns according to [SECURITY.md](SECURITY.md).

## License

MIT — see [LICENSE](LICENSE).
