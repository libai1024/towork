#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/towork-widget-count.XXXXXX")"
trap 'rm -rf -- "$out"' EXIT
package_path="com/towork/towork"
javac --release 17 -Xlint:all -Werror -d "$out" \
  "android/app/src/main/java/$package_path/TodayWidgetCount.java" \
  "android/app/src/test/java/$package_path/TodayWidgetCountFixture.java"
java -cp "$out" com.towork.towork.TodayWidgetCountFixture
