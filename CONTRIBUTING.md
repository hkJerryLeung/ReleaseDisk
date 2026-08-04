# Contributing

Thanks for helping improve ReleaseDisk.

1. Fork the repository and create a focused branch.
2. Keep process-termination changes conservative and preserve the existing identity checks.
3. Run `./scripts/verify.sh`.
4. Explain the user-facing behavior and safety impact in the pull request.

Bug reports should include the macOS version, Mac architecture, ReleaseDisk version, expected behavior, and steps to reproduce. Remove personal paths, volume names, filenames, and process details before posting logs or screenshots.

Do not weaken PID, start-time, user-ID, executable-path, volume-scope, self-process, PID 1, or unknown-identity checks. Never add silent force termination or treat an empty blocker list as permission to unplug a drive.
