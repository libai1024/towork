#!/usr/bin/env bash
# Live, opt-in test. Never put a key in dart-defines, logs or the APK.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
fail() { echo "$*" >&2; exit 1; }
[[ "$#" == 1 && "$1" == --allow-paid-requests ]] ||
  fail 'Live model calls cost money. See tool/free_probes/README.md first.'
device=${TOWORK_RELAY_DEVICE:?Specify a clean disposable Android emulator.}
endpoint=${TOWORK_RELAY_BASE_URL:?Supply the public HTTPS API base.}
model=${TOWORK_RELAY_MODEL:?Supply an allowed model ID.}
out=${TOWORK_RELAY_REPORT:?Specify a fresh local report directory.}
key=${TOWORK_RELAY_KEY_FILE:?Supply an external test key file.}
scenario=${TOWORK_RELAY_SCENARIO:-todos}
[[ "$scenario" == todos || "$scenario" == tables ]] || fail 'Expected todos or tables.'
package=com.towork.towork
cache=cache/towork-qa
[[ "$device" =~ ^emulator-[0-9]+$ ]] || fail 'Only disposable emulators are supported.'
device_adb() { adb -s "$device" "$@"; }
[[ $(device_adb shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]] || fail 'Emulator unavailable.'
installed=$(device_adb shell pm list packages -u "$package" | tr -d '\r')
[[ -z "$installed" ]] || fail 'Use a clean emulator with no ToWork installation or retained app data.'
python3 - "$key" "$endpoint" "$model" <<'PY'
import os, pathlib, re, stat, sys, urllib.parse
key = pathlib.Path(sys.argv[1]).resolve(strict=True)
info = key.stat()
if (pathlib.Path.cwd().resolve() in key.parents or not stat.S_ISREG(info.st_mode)
        or info.st_uid != os.getuid() or info.st_mode & 0o077 or not 0 < info.st_size <= 4096):
    sys.exit("Use a restricted, owner-only test file outside the checkout.")
url = urllib.parse.urlsplit(sys.argv[2])
if (url.scheme != 'https' or not url.hostname or url.username is not None or
        url.query or url.fragment or not re.fullmatch(r'https://[a-zA-Z0-9.:-]+(/[a-zA-Z0-9./_-]*)?', sys.argv[2])):
    sys.exit("Use a public HTTPS base without credentials, query, or fragment.")
if not re.fullmatch(r'[a-zA-Z0-9._:/-]+', sys.argv[3]):
    sys.exit("Invalid model ID.")
PY
mkdir -p "$(dirname "$out")"
mkdir "$out"
bash tool/fetch_asr_models.sh >"$out/offline.log" 2>&1 ||
  fail 'Offline model verification failed.'
flutter test --no-pub --reporter expanded -d "$device" \
  --dart-define=TOWORK_LIGHT_PREVIEW=true \
  --dart-define=TOWORK_ANDROID_RELAY_TEST=true \
  --dart-define="TOWORK_RELAY_SCENARIO=$scenario" \
  --dart-define="TOWORK_RELAY_BASE_URL=$endpoint" \
  --dart-define="TOWORK_RELAY_MODEL=$model" \
  integration_test/free_real_kimi_todo_chain_test.dart >"$out/flutter.log" 2>&1 &
runner=$!
cleanup() {
  if kill -0 "$runner" 2>/dev/null; then
    kill "$runner" 2>/dev/null || true
    wait "$runner" 2>/dev/null || true
  fi
  device_adb shell run-as "$package" rm -f "$cache/staged" "$cache/credential" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT TERM
present() { device_adb shell run-as "$package" test -f "$cache/$1" >/dev/null 2>&1; }
sent=0
copied=0
while kill -0 "$runner" 2>/dev/null; do
  if [[ $sent == 0 ]] && present ready; then
    device_adb shell -T "run-as $package sh -c 'umask 077; cat >$cache/staged && mv $cache/staged $cache/credential'" <"$key"
    sent=1
    echo 'Credential delivered to the disposable test.'
  elif [[ $sent == 1 ]] && present complete; then
    for name in stages.jsonl start.png create.png edit.png query.png complete.png \
      delete-propose.png delete-accept.png undo.png askall-propose.png askall-accept.png \
      table-propose.png table-accept.png rows-propose.png rows-refresh.png \
      rows-partial.png rows-rejected.png rows-reopen.png rows-undo.png \
      credential-error.png output-limit.png failure.png; do
      if present "$name"; then
        device_adb exec-out run-as "$package" cat "$cache/$name" >"$out/$name"
      fi
    done
    device_adb shell run-as "$package" touch "$cache/copied"
    copied=1
    break
  fi
  (( SECONDS < 1100 )) || fail 'Timed out waiting for the Android test.'
  sleep 0.5
done
wait "$runner" || fail "Test failed. Inspect the restricted report in $out."
[[ $copied == 1 && -s "$out/stages.jsonl" && -s "$out/credential-error.png" ]] ||
  fail 'Live run did not produce the expected evidence.'
echo "Live Android UI test passed. Local report in $out."
