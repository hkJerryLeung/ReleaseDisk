#!/bin/zsh

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
version="$(
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$project_root/Resources/Info.plist"
)"
build="$(
  /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
    "$project_root/Resources/Info.plist"
)"
dist_dir="$project_root/dist/mas"
app_bundle="$dist_dir/ReleaseDisk.app"
pkg_path="$dist_dir/ReleaseDisk-v${version}-mas.pkg"
apple_id="${ASC_APPLE_ID:-hkjerryleung@gmail.com}"
asc_password="${ASC_PASSWORD:-}"

"$script_dir/build-app.sh" release mas

installer_identity="${MAS_INSTALLER_IDENTITY:-}"
if [[ -z "$installer_identity" ]]; then
  installer_identity="$(
    security find-identity -v -p codesigning 2>/dev/null \
      | sed -n 's/.*"\(3rd Party Mac Developer Installer: .*\)".*/\1/p' \
      | head -n 1
  )"
fi
if [[ -z "$installer_identity" ]]; then
  installer_identity="$(
    security find-identity -v 2>/dev/null \
      | sed -n 's/.*"\(3rd Party Mac Developer Installer: .*\)".*/\1/p' \
      | head -n 1
  )"
fi
if [[ -z "$installer_identity" ]]; then
  installer_identity="$(
    security find-identity -v 2>/dev/null \
      | sed -n 's/.*"\(Mac Installer Distribution: .*\)".*/\1/p' \
      | head -n 1
  )"
fi

if [[ -z "$installer_identity" ]]; then
  print -u2 "No Mac Installer Distribution identity found."
  print -u2 "Create a Mac Installer Distribution certificate, then re-run:"
  print -u2 "  $0"
  print -u2 "Unsigned MAS app is at: $app_bundle"
  exit 1
fi

rm -f "$pkg_path"
productbuild \
  --component "$app_bundle" /Applications \
  --sign "$installer_identity" \
  "$pkg_path"

print "Built $pkg_path"
print "Installer identity: $installer_identity"
print "Version $version ($build)"

if [[ -z "$asc_password" ]]; then
  print -u2 "Set ASC_PASSWORD to an app-specific password to upload."
  print "$pkg_path"
  exit 0
fi

xcrun altool --upload-app \
  --type macos \
  --file "$pkg_path" \
  --username "$apple_id" \
  --password "$asc_password"

print "Uploaded to App Store Connect."
print "$pkg_path"
