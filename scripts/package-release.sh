#!/bin/zsh

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
version="$(
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$project_root/Resources/Info.plist"
)"
asset_name="ReleaseDisk-v${version}.zip"
dist_dir="$project_root/dist"
app_bundle="$dist_dir/ReleaseDisk.app"
zip_path="$dist_dir/$asset_name"
sums_path="$dist_dir/SHA256SUMS"

"$script_dir/build-app.sh" release >/dev/null

rm -f "$zip_path" "$sums_path"
(
  cd "$dist_dir"
  ditto -c -k --sequesterRsrc --keepParent "ReleaseDisk.app" "$asset_name"
  shasum -a 256 "$asset_name" > SHA256SUMS
)

print "$zip_path"
print "$sums_path"
