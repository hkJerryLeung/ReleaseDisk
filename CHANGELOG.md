# Changelog

## v0.3.6

- Display external drives in a compact grid that adapts to the panel width.
- Show each drive’s name, capacity, and scan status. Open a drive card to see its processes and controls.
- Keep the panel below the menu bar and resize its contents with the window.
- Stop waiting when a drive scan times out, retain results from other drives, and retry failed drives once.
- Queue a follow-up scan when a drive changes during a scan.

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
