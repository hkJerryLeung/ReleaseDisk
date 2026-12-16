# Changelog

## v0.4.0 — Unreleased

- Filter the resizable drive grid by usage or possible writes. Expand a drive to see its processes, file paths and Finder controls.
- Offer normal macOS eject in both editions. Recheck the volume identity, warn about possible writes and refresh after each attempt.
- Move bulk force quit into the drive menu. Confirm a normal stop for possible writers and ask before relaunching Finder.
- Read mounted-drive descriptions from Disk Arbitration and IOKit. Scan up to three drives at a time, retry failed drives once and keep results for other drives.
- Show the installed version, build number, GitHub version and last successful check in Settings. Reject mismatched ZIPs and invalid signatures. Swap the app bundles atomically and roll back on launch failure.
- Require a new version, Developer ID signing and successful Apple notarization before packaging a public update.

## v0.3.5 — 2026-08-12

- Removed the blue focus ring on selected toolbar and action buttons.
- Strengthened disk-card borders and made section dividers more visible.
- Shortened Force Quit All to an X icon plus All.
- Simplified the footer website and Buy Me a Coffee controls to icon-only buttons.
- Added a DMG release package alongside the existing zip archive.
- Locked the menu bar icon to the external-drive warning glyph so it no longer switches to a refresh glyph while scanning.
- Signed release builds with Developer ID Application, Hardened Runtime, and Apple notarization.
- Added a Mac App Store inspect-only build that lists blockers and can eject a drive, but does not stop processes.

### Distribution status

The v0.3.5 GitHub archive is an Apple Silicon build. It is Developer ID signed and Apple-notarized. The Mac App Store edition is a separate sandboxed build.

## v0.3.4 — 2026-08-04

- Added visible Stop and Force Quit actions to every detected process row, including Apple and macOS processes.
- Apple, system, root, and other-user processes are now signalled after identity revalidation; macOS permission or SIP refusals are reported in the app.
- Retained PID-reuse, volume-scope, self-process, PID 1, and unknown-identity safeguards.

### Distribution status

The v0.3.4 release archive is an Apple Silicon private preview. It is ad-hoc signed and not Apple-notarized.

## v0.3.3 — 2026-08-04

- Added an Open at Login toggle in Settings, backed by `SMAppService`, with a System Settings deep link when approval is required.

### Distribution status

The v0.3.3 release archive is an Apple Silicon private preview. It is ad-hoc signed and not Apple-notarized.

## v0.3.2 — 2026-08-03

- Added a Finder-only Safe Release action for verified read-only drive handles. It revalidates the exact process identity, sends `SIGTERM` only, and never participates in bulk or force-quit actions.

### Distribution status

The v0.3.2 release archive is an Apple Silicon private preview. It is ad-hoc signed and not Apple-notarized.

## v0.3.1 — 2026-07-31

- Added in-app update checks from GitHub Releases.
- Shortened the busy update button label to Checking / Downloading / Installing.
- Made process-list text white and aligned row icons with titles.
- Removed the header subtitle under ReleaseDisk.
- Published release archives as `ReleaseDisk-vX.Y.Z.zip`.

### Distribution status

The v0.3.1 release archive is an Apple Silicon private preview. It is ad-hoc signed and not Apple-notarized.

## v0.3.0 — 2026-07-31

- Added mounted external-drive discovery and automatic rescanning.
- Added process, PID, path, and possible-write-state inspection.
- Added normal Stop and confirmed Force Quit actions.
- Added drive-level Kill All with identity revalidation and protected-process safeguards.
- Added English, Traditional Chinese (Hong Kong), Simplified Chinese, and Japanese.
- Added the WWT product link, Buy Me a Coffee link, app icon, and menu-bar status icon.
- Published the source under the MIT License.

### Distribution status

The v0.3.0 release archive is an Apple Silicon private preview. It is ad-hoc signed and not Apple-notarized.
