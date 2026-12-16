#!/bin/zsh

set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/.." && pwd)"
source_app="$project_root/dist/ReleaseDisk.app"
destination_app="${1:-/Applications/ReleaseDisk.app}"

if [[ "${destination_app:t}" != "ReleaseDisk.app" ]]; then
  print -u2 "安裝目標必須係一個名為 ReleaseDisk.app 嘅 app bundle。"
  exit 2
fi

if [[ "$destination_app" == /Volumes/* ]]; then
  print -u2 "ReleaseDisk 必須安裝到 Mac 內置磁碟，否則會鎖住外置磁碟。"
  exit 2
fi

"$script_dir/build-app.sh" release >/dev/null

# Stage and verify on the destination volume before stopping the running copy.
if [[ -L "$destination_app" || ( -e "$destination_app" && "$(plutil -extract CFBundleIdentifier raw "$destination_app/Contents/Info.plist" 2>/dev/null || true)" != com.wwt.ReleaseDisk ) ]]; then
  print -u2 "The existing destination is not a ReleaseDisk bundle."
  exit 1
fi
stage_dir="$(mktemp -d "${destination_app:h}/.ReleaseDisk-install.XXXXXX")"
cleanup() {
  if [[ -d "$stage_dir/previous.app" && ! -e "$destination_app" ]]; then
    mv "$stage_dir/previous.app" "$destination_app" || return 1
  fi
  rm -rf "$stage_dir"
}
trap cleanup EXIT
ditto "$source_app" "$stage_dir/ReleaseDisk.app"
codesign --verify --deep --strict "$stage_dir/ReleaseDisk.app"
if [[ -d "$destination_app" ]]; then
  backup_dir="$project_root/dist/Backups"
  mkdir -p "$backup_dir"
  backup="$backup_dir/ReleaseDisk-$(date +%Y%m%d-%H%M%S).zip"
  ditto -c -k --sequesterRsrc --keepParent "$destination_app" "$backup"
  unzip -tq "$backup" >/dev/null
  print "Backup: $backup"
fi

running_pids="$(pgrep -x ReleaseDisk 2>/dev/null || true)"
matching_pids=()

if [[ -n "$running_pids" ]]; then
  while IFS= read -r pid; do
    executable_path="$(ps -p "$pid" -o comm= 2>/dev/null || true)"
    if [[ "$executable_path" == "$destination_app/Contents/MacOS/ReleaseDisk" ]]; then
      if kill -TERM "$pid" 2>/dev/null; then
        matching_pids+=("$pid")
      fi
    fi
  done <<< "$running_pids"
fi

if (( ${#matching_pids[@]} > 0 )); then
  for _ in {1..20}; do
    still_running=false
    for pid in "${matching_pids[@]}"; do
      if kill -0 "$pid" 2>/dev/null; then
        still_running=true
        break
      fi
    done

    if [[ "$still_running" == false ]]; then
      break
    fi
    sleep 0.1
  done

  for pid in "${matching_pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
      print -u2 "現有 ReleaseDisk 未能正常結束，已取消安裝。"
      exit 1
    fi
  done
fi

if [[ -d "$destination_app" ]]; then
  mv "$destination_app" "$stage_dir/previous.app"
fi
mv "$stage_dir/ReleaseDisk.app" "$destination_app"
if ! open "$destination_app"; then
  mv "$destination_app" "$stage_dir/ReleaseDisk.app"
  exit 1
fi
print "$destination_app"
