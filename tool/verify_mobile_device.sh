#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
platform="$1"
device="$2"
out="build/mobile-verification/$platform"
mkdir -p "$out"
git rev-parse HEAD > "$out/source.txt"
run_ui() {
  flutter test --no-pub --reporter expanded -d "$device" integration_test/free_workspace_ui_test.dart >"$out/ui.log" 2>&1
}

recover_android_startup() {
  # Retry only a disconnected emulator before Flutter has started the test.
  # An assertion, app crash, or a connected device with a DDS error must fail.
  [[ "$platform" == android && "$device" =~ ^emulator-[0-9]+$ ]] || return 1
  grep -Eq '\+0 -1: loading .*/integration_test/free_workspace_ui_test\.dart \[E\]' "$out/ui.log" || return 1
  grep -Fq '/integration_test/free_workspace_ui_test.dart": Failed to start Dart Development Service' "$out/ui.log" || return 1
  local state deadline
  state=$(adb -s "$device" get-state 2>&1) || true
  [[ "$state" == offline || "$state" == *"device offline"* ]] || return 1

  echo "Android emulator offline during DDS startup. Waiting for $device before one retry." >&2
  deadline=$((SECONDS + 45))
  while (( SECONDS < deadline )); do
    if [[ $(adb -s "$device" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; then
      mv "$out/ui.log" "$out/ui-dds-offline.log" || return 1
      run_ui
      return
    fi
    sleep 1
  done
  return 1
}

if ! run_ui && ! recover_android_startup; then
  cat "$out/ui.log"
  if [[ "$platform" == android ]]; then
    adb -s "$device" exec-out screencap -p > "$out/ui-failure.png" || true
    adb -s "$device" logcat -d -t 2000 flutter:I AndroidRuntime:E '*:S' > "$out/ui-host.log" 2>&1 || true
  else
    xcrun simctl io "$device" screenshot "$out/ui-failure.png"
  fi
  exit 1
fi
python3 tool/mobile_workspace_smoke.py "$platform" "$device" --artifacts "$out" 2>&1 | tee "$out/process.log"
