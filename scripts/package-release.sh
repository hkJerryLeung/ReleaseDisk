#!/bin/zsh

set -euo pipefail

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

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT

"$script_dir/build-app.sh" release >/dev/null

rm -f "$zip_path" "$dmg_path" "$sums_path"

(
  cd "$dist_dir"
  ditto -c -k --sequesterRsrc --keepParent "ReleaseDisk.app" "$zip_name"
)

ditto "$app_bundle" "$stage_dir/ReleaseDisk.app"
ln -s /Applications "$stage_dir/Applications"

hdiutil create \
  -volname "$vol_name" \
  -srcfolder "$stage_dir" \
  -ov \
  -format UDZO \
  "$dmg_path" \
  >/dev/null

(
  cd "$dist_dir"
  {
    shasum -a 256 "$zip_name"
    shasum -a 256 "$dmg_name"
  } > SHA256SUMS
)

print "$zip_path"
print "$dmg_path"
print "$sums_path"
