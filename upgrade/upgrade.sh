#!/usr/bin/env bash
# Saves posts with the version before, installs the new one over it, then compares the databases.
# Usage, from the QuaX checkout: upgrade.sh <old apk> <new apk> <output dir>
set -euo pipefail
old=$1 new=$2 out=$3
here=$(cd "$(dirname "$0")" && pwd)
package=com.teskann.quax
mkdir -p "$out"

open_post() { adb shell am start -W -a android.intent.action.VIEW -d "https://x.com/quax_tests/status/$1" "$package"; }
flow() { maestro test --debug-output "$out/maestro-$1" "$here/$1.yaml"; }
pull_database() {
  adb shell am force-stop "$package"
  sleep 2
  local files
  files=$(adb shell run-as "$package" ls -l databases)
  echo "$files"
  adb exec-out run-as "$package" cat databases/quax.db > "$1"
  # Holds what is not yet in the main file
  if grep -q 'quax.db-wal' <<< "$files"; then
    adb exec-out run-as "$package" cat databases/quax.db-wal > "$1-wal"
  fi
  ls -l "$1"*
}
# Written as it goes, as the emulator may die. Without it, adb would wait for it forever
adb logcat > "$out/logcat.txt" &
trap 'free -m; sudo dmesg | tail -15; timeout 20 adb exec-out screencap -p > "$out/last-screen.png" || true' EXIT

echo "Android $(adb shell getprop ro.build.version.release), SQLite $(adb shell sqlite3 --version 2>/dev/null | cut -c1-20 || echo unknown)"
dart run tool/mock_x/server.dart > "$out/mock_x.log" 2>&1 &
server=$!
adb shell settings put global hide_error_dialogs 1
# It crashes on Android 7, and its dialog covers the app
adb shell pm disable-user com.google.android.apps.messaging || true
adb reverse tcp:8787 tcp:8787

adb install -r "$old"
cat > tool/mock_x/print_preferences.dart <<'D'
import 'app_preferences.dart';

void main() => print(sharedPreferencesXml(emulatorPreferences));
D
dart run tool/mock_x/print_preferences.dart > "$out/prefs.xml"
adb push "$out/prefs.xml" /data/local/tmp/prefs.xml
adb shell "cat /data/local/tmp/prefs.xml | run-as $package sh -c 'mkdir -p shared_prefs && cat > shared_prefs/FlutterSharedPreferences.xml'"

open_post 2095918690092884214
flow before-folder
open_post 2095912922601975848
flow before-unfiled

pull_database "$out/before.db"
python3 "$here/database.py" fill "$out/before.db"
rm -f "$out/before.db-wal" "$out/before.db-shm"
adb push "$out/before.db" /data/local/tmp/quax.db
adb shell "cat /data/local/tmp/quax.db | run-as $package sh -c 'cat > databases/quax.db && rm -f databases/quax.db-wal databases/quax.db-shm'"

adb install -r "$new"
flow launch
if [ "$new" != "$old" ]; then
  pull_database "$out/after.db"
  python3 "$here/database.py" compare "$out/before.db" "$out/after.db"
fi
free -m
adb shell dumpsys meminfo "$package" | grep -E "TOTAL|Graphics" || true
flow after
kill $server
