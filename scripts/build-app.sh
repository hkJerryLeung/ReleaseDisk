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
entitlements="$project_root/Resources/ReleaseDisk.entitlements"
default_developer_id='Developer ID Application: Leung Ka Po (DG5D2F93WX)'

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT

resolve_signing_identity() {
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    print -- "$CODESIGN_IDENTITY"
    return
  fi

  if [[ "$configuration" == "debug" ]]; then
    print -- "-"
    return
  fi

  if security find-identity -v -p codesigning 2>/dev/null \
    | grep -F "$default_developer_id" >/dev/null; then
    print -- "$default_developer_id"
    return
  fi

  local discovered
  discovered="$(
    security find-identity -v -p codesigning 2>/dev/null \
      | sed -n 's/.*"\(Developer ID Application: .*\)".*/\1/p' \
      | head -n 1
  )"
  if [[ -n "$discovered" ]]; then
    print -- "$discovered"
    return
  fi

  print -u2 "No Developer ID Application identity found."
  print -u2 "Install your Apple Developer certificate, or set CODESIGN_IDENTITY."
  print -u2 "Falling back to ad-hoc signing for this local build."
  print -- "-"
}

sign_app() {
  local app="$1"
  local identity="$2"
  local binary="$app/Contents/MacOS/ReleaseDisk"

  if [[ "$identity" == "-" ]]; then
    codesign --force --deep --sign - "$app"
  else
    codesign \
      --force \
      --options runtime \
      --timestamp \
      --entitlements "$entitlements" \
      --sign "$identity" \
      "$binary"
    codesign \
      --force \
      --options runtime \
      --timestamp \
      --entitlements "$entitlements" \
      --sign "$identity" \
      "$app"
  fi

  codesign --verify --deep --strict --verbose=2 "$app"
}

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
plutil -lint "$entitlements" >/dev/null

signing_identity="$(resolve_signing_identity)"
sign_app "$stage_app" "$signing_identity"

mkdir -p "$dist_dir"
rm -rf "$app_bundle"
ditto "$stage_app" "$app_bundle"

print "Signed with: $signing_identity"
print "$app_bundle"
