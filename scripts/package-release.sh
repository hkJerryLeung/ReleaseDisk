#!/bin/zsh

set -euo pipefail

# XCTest and notarytool require full Xcode. Leave the system selection unchanged.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
version="$(
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$project_root/Resources/Info.plist"
)"
zip_name="ReleaseDisk-v${version}.zip"
dmg_name="ReleaseDisk-v${version}.dmg"
vol_name="ReleaseDisk ${version}"
dist_dir="$project_root/dist"
app_bundle="$dist_dir/ReleaseDisk.app"
zip_path="$dist_dir/$zip_name"
dmg_path="$dist_dir/$dmg_name"
sums_path="$dist_dir/SHA256SUMS"
stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/releasedisk-dmg.XXXXXX")"

notary_profile="${NOTARY_PROFILE:-ReleaseDisk}"

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT

# Older clients compare only the public tag and require this exact ZIP name.
autoload -Uz is-at-least
latest_tag="$(curl -fsSL --max-time 15 https://api.github.com/repos/hkJerryLeung/ReleaseDisk/releases/latest |
  plutil -extract tag_name raw -o - -)"
if [[ ! "$latest_tag" =~ '^v[0-9]+[.][0-9]+[.][0-9]+$' ]] || is-at-least "$version" "${latest_tag#v}"; then
  print -u2 "ReleaseDisk v$version must be newer than the current release ($latest_tag)."
  exit 1
fi

ready=true
if ! security find-identity -v -p codesigning | grep -E 'Developer ID Application: .*[(]DG5D2F93WX[)]' >/dev/null; then
  print -u2 "Missing a Developer ID Application identity for team DG5D2F93WX."
  ready=false
fi
if ! xcrun notarytool history --keychain-profile "$notary_profile" >/dev/null; then
  print -u2 "Cannot use notarytool profile $notary_profile."
  ready=false
fi
if [[ "$ready" != true ]]; then
  print -u2 "No release packaged. Use scripts/build-app.sh release for local testing."
  exit 1
fi

"$script_dir/build-app.sh" release >/dev/null
requirement='anchor apple generic and identifier "com.wwt.ReleaseDisk" and certificate leaf[subject.OU] = "DG5D2F93WX" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
codesign --verify --deep --strict "-R=$requirement" "$app_bundle"
test "$(plutil -extract CFBundleShortVersionString raw "$app_bundle/Contents/Info.plist")" = "$version"

mkdir "$stage_dir/image"
ditto "$app_bundle" "$stage_dir/image/ReleaseDisk.app"
ln -s /Applications "$stage_dir/image/Applications"
hdiutil create -volname "$vol_name" -srcfolder "$stage_dir/image" -format UDZO "$stage_dir/$dmg_name" >/dev/null

print "Submitting $dmg_name for notarization…"
xcrun notarytool submit "$stage_dir/$dmg_name" --keychain-profile "$notary_profile" \
  --wait --output-format json > "$stage_dir/submission.json"
if [[ "$(plutil -extract status raw "$stage_dir/submission.json")" != Accepted ]]; then
  print -u2 "Apple did not accept the release. Check notarytool history for details."
  exit 1
fi

xcrun stapler staple "$stage_dir/$dmg_name"
xcrun stapler validate "$stage_dir/$dmg_name"
xcrun stapler staple "$app_bundle"
xcrun stapler validate "$app_bundle"
spctl --assess --type execute -v "$app_bundle"

# Package only the verified, stapled app and test the same archive clients extract.
ditto -c -k --sequesterRsrc --keepParent "$app_bundle" "$stage_dir/$zip_name"
ditto -x -k "$stage_dir/$zip_name" "$stage_dir/check"
codesign --verify --deep --strict "-R=$requirement" "$stage_dir/check/ReleaseDisk.app"
xcrun stapler validate "$stage_dir/check/ReleaseDisk.app"

(
  cd "$stage_dir"
  shasum -a 256 "$zip_name" "$dmg_name" > SHA256SUMS
)
mv -f "$stage_dir/$zip_name" "$zip_path"
mv -f "$stage_dir/$dmg_name" "$dmg_path"
mv -f "$stage_dir/SHA256SUMS" "$sums_path"
print "$zip_path"
print "$dmg_path"
print "$sums_path"
