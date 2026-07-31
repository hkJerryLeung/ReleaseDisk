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

rm -rf "$destination_app"
ditto "$source_app" "$destination_app"
codesign --verify --deep --strict --verbose=2 "$destination_app"

open "$destination_app"
print "$destination_app"
