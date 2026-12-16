#!/bin/zsh

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
configuration="${1:-release}"
distribution="${2:-direct}"

if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
  print -u2 "Usage: $0 [release|debug] [direct|mas]"
  exit 2
fi

if [[ "$distribution" != "direct" && "$distribution" != "mas" ]]; then
  print -u2 "Usage: $0 [release|debug] [direct|mas]"
  exit 2
fi

dist_dir="$project_root/dist"
if [[ "$distribution" == "mas" ]]; then
  dist_dir="$project_root/dist/mas"
fi
app_bundle="$dist_dir/ReleaseDisk.app"
stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/releasedisk-build.XXXXXX")"
stage_app="$stage_dir/ReleaseDisk.app"
iconset_dir="$stage_dir/ReleaseDisk.iconset"
icon_master="$project_root/Resources/ReleaseDiskIcon.png"
app_resources="$project_root/Resources/AppBundle"
privacy_manifest="$project_root/Resources/PrivacyInfo.xcprivacy"
if [[ "$distribution" == "mas" ]]; then
  entitlements="$project_root/Resources/ReleaseDisk.mas.entitlements"
else
  entitlements="$project_root/Resources/ReleaseDisk.entitlements"
fi
default_developer_id='Developer ID Application: Leung Ka Po (DG5D2F93WX)'
provisioning_profile="${MAS_PROVISIONING_PROFILE:-$project_root/Resources/ReleaseDisk.mas.provisionprofile}"

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT

resolve_signing_identity() {
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    print -- "$CODESIGN_IDENTITY"
    return
  fi

  if [[ "$configuration" == "debug" && "$distribution" != "mas" ]]; then
    print -- "-"
    return
  fi

  if [[ "$distribution" == "mas" ]]; then
    if [[ -n "${MAS_CODESIGN_IDENTITY:-}" ]]; then
      print -- "$MAS_CODESIGN_IDENTITY"
      return
    fi

    local mas_identity
    mas_identity="$(
      security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Apple Distribution: .*\)".*/\1/p' \
        | head -n 1
    )"
    if [[ -z "$mas_identity" ]]; then
      mas_identity="$(
        security find-identity -v -p codesigning 2>/dev/null \
          | sed -n 's/.*"\(3rd Party Mac Developer Application: .*\)".*/\1/p' \
          | head -n 1
      )"
    fi
    if [[ -n "$mas_identity" ]]; then
      print -- "$mas_identity"
      return
    fi

    mas_identity="$(
      security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Apple Development: .*\)".*/\1/p' \
        | head -n 1
    )"
    if [[ -n "$mas_identity" ]]; then
      print -u2 "No Mac App Store distribution identity found; using Apple Development for a local MAS test build."
      print -u2 "This build cannot be uploaded to App Store Connect."
      print -- "$mas_identity"
      return
    fi

    print -u2 "No Mac App Store distribution identity found."
    print -u2 "Create an Apple Distribution certificate, or set MAS_CODESIGN_IDENTITY."
    if [[ "$configuration" == "debug" ]]; then
      print -- "-"
      return
    fi
    exit 1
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

swift_build_args=(
  --package-path "$project_root"
  --configuration "$configuration"
)
if [[ "$distribution" == "mas" ]]; then
  swift_build_args+=(-Xswiftc -DAPP_STORE)
fi

swift build "${swift_build_args[@]}"

binary_dir="$(swift build "${swift_build_args[@]}" --show-bin-path)"

mkdir -p "$stage_app/Contents/MacOS"
mkdir -p "$stage_app/Contents/Resources"

install -m 755 "$binary_dir/ReleaseDisk" "$stage_app/Contents/MacOS/ReleaseDisk"
install -m 644 "$project_root/Resources/Info.plist" "$stage_app/Contents/Info.plist"
ditto "$app_resources" "$stage_app/Contents/Resources"
install -m 644 "$privacy_manifest" "$stage_app/Contents/Resources/PrivacyInfo.xcprivacy"
if [[ "$distribution" == "mas" && -f "$provisioning_profile" ]]; then
  install -m 644 "$provisioning_profile" "$stage_app/Contents/embedded.provisionprofile"
fi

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
if [[ "$distribution" == "direct" && "$signing_identity" == "-" ]]; then
  # A local build should still offer the signed release with the same version.
  plutil -insert ReleaseDiskLocalBuild -bool YES "$stage_app/Contents/Info.plist"
fi
sign_app "$stage_app" "$signing_identity"

mkdir -p "$dist_dir"
rm -rf "$app_bundle"
ditto "$stage_app" "$app_bundle"

print "Distribution: $distribution"
print "Signed with: $signing_identity"
print "$app_bundle"
