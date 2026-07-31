#!/bin/zsh

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
configuration="${1:-release}"

if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
  print -u2 "Usage: $0 [release|debug]"
  exit 2
fi

dist_dir="$project_root/dist"
app_bundle="$dist_dir/ReleaseDisk.app"
stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/releasedisk-build.XXXXXX")"
stage_app="$stage_dir/ReleaseDisk.app"
iconset_dir="$stage_dir/ReleaseDisk.iconset"
icon_master="$project_root/Resources/ReleaseDiskIcon.png"
app_resources="$project_root/Resources/AppBundle"

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT

swift build \
  --package-path "$project_root" \
  --configuration "$configuration"

binary_dir="$(swift build \
  --package-path "$project_root" \
  --configuration "$configuration" \
  --show-bin-path)"

mkdir -p "$stage_app/Contents/MacOS"
mkdir -p "$stage_app/Contents/Resources"

install -m 755 "$binary_dir/ReleaseDisk" "$stage_app/Contents/MacOS/ReleaseDisk"
install -m 644 "$project_root/Resources/Info.plist" "$stage_app/Contents/Info.plist"
ditto "$app_resources" "$stage_app/Contents/Resources"

mkdir -p "$iconset_dir"
for specification in \
  "16 icon_16x16.png" \
  "32 icon_16x16@2x.png" \
  "32 icon_32x32.png" \
  "64 icon_32x32@2x.png" \
  "128 icon_128x128.png" \
  "256 icon_128x128@2x.png" \
  "256 icon_256x256.png" \
  "512 icon_256x256@2x.png" \
  "512 icon_512x512.png" \
  "1024 icon_512x512@2x.png"
do
  size="${specification%% *}"
  filename="${specification#* }"
  sips \
    -z "$size" "$size" \
    "$icon_master" \
    --out "$iconset_dir/$filename" \
    >/dev/null
done

iconutil \
  -c icns \
  "$iconset_dir" \
  -o "$stage_app/Contents/Resources/ReleaseDisk.icns"

plutil -lint "$stage_app/Contents/Info.plist" >/dev/null
codesign --force --deep --sign - "$stage_app"
codesign --verify --deep --strict --verbose=2 "$stage_app"

mkdir -p "$dist_dir"
rm -rf "$app_bundle"
ditto "$stage_app" "$app_bundle"

print "$app_bundle"
