#!/usr/bin/env bash
# Make a local QA APK with a preview version suffix. No release feed, website or patch is published.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(python3 tool/check_release_version.py)"
revision="$(git rev-parse --short HEAD)"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
signer="$(ls -d "$sdk"/build-tools/*/apksigner | sort -V | tail -1)"
aapt="$(dirname "$signer")/aapt"
[[ -x "$signer" && -x "$aapt" ]] || { echo "Android build tools are missing" >&2; exit 1; }
[[ -r "${TOWORK_ANDROID_SIGNING_FILE:-android/key.properties}" ]] || { echo "Configure Android signing first" >&2; exit 1; }

bash tool/fetch_asr_models.sh
TOWORK_ANDROID_LIGHT_PREVIEW=1 bash tool/build_android_host.sh
apk=build/app/outputs/flutter-apk/app-release.apk
python3 tool/verify_android_artifact.py "$aapt" "$apk" --light-preview
"$signer" verify "$apk"

digest="$(shasum -a 256 "$apk" | awk '{print $1}')"
folder="build/previews/$version"
filename="towork-${version%+*}-${version#*+}-light-$revision-${digest:0:10}-arm64.apk"
mkdir -p "$folder"
cp "$apk" "$folder/$filename"
(
  cd "$folder"
  printf '%s  %s\n' "$digest" "$filename" > "$filename.sha256"
  shasum -a 256 -c "$filename.sha256"
)
echo "$folder/$filename"
