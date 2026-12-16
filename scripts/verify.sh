#!/bin/zsh

set -euo pipefail

# XCTest and notarytool require full Xcode. Leave the system selection unchanged.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"

swift test \
  --package-path "$project_root" \
  -Xswiftc -warnings-as-errors
"$script_dir/build-app.sh" release >/dev/null

app_bundle="$project_root/dist/ReleaseDisk.app"
plutil -lint "$app_bundle/Contents/Info.plist"

for language in en zh-Hant zh-Hans ja; do
  strings_file="$app_bundle/Contents/Resources/$language.lproj/Localizable.strings"
  test -f "$strings_file"
  plutil -lint "$strings_file"
done

test -f "$app_bundle/Contents/Resources/WWTLogo.png"
test -f "$app_bundle/Contents/Resources/ReleaseDisk.icns"
test -f "$app_bundle/Contents/Resources/PrivacyInfo.xcprivacy"

if [[ "$(plutil -extract ITSAppUsesNonExemptEncryption raw "$app_bundle/Contents/Info.plist")" != "false" ]]; then
  print -u2 "ITSAppUsesNonExemptEncryption must be false."
  exit 1
fi

if [[ "$(plutil -extract CFBundleDevelopmentRegion raw "$app_bundle/Contents/Info.plist")" != "en" ]]; then
  print -u2 "CFBundleDevelopmentRegion must be en."
  exit 1
fi

if [[ "$(plutil -extract CFBundleIconFile raw "$app_bundle/Contents/Info.plist")" != "ReleaseDisk.icns" ]]; then
  print -u2 "CFBundleIconFile is missing or incorrect."
  exit 1
fi

codesign --verify --deep --strict --verbose=2 "$app_bundle"

print "ReleaseDisk verification passed"
