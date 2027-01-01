#!/usr/bin/env bash
# Opens the Saved tab 8 times on the database filled by upgrade.sh, and tells what stopped if something did.
# Usage, from the QuaX checkout: open-saved.sh <apk> <database> <output dir>
set -uo pipefail
apk=$1 database=$2 out=$3
here=$(cd "$(dirname "$0")" && pwd)
package=com.teskann.quax
mkdir -p "$out"
dart run tool/mock_x/server.dart > "$out/mock_x.log" 2>&1 &
set -e
adb shell settings put global hide_error_dialogs 1
adb reverse tcp:8787 tcp:8787
adb logcat > "$out/logcat.txt" &
adb install -r "$apk"
cat > tool/mock_x/print_preferences.dart <<'D'
import 'app_preferences.dart';

void main() => print(sharedPreferencesXml(emulatorPreferences));
D
dart run tool/mock_x/print_preferences.dart > "$out/prefs.xml"
adb push "$out/prefs.xml" /data/local/tmp/prefs.xml
adb push "$database" /data/local/tmp/quax.db
adb shell "cat /data/local/tmp/prefs.xml | run-as $package sh -c 'mkdir -p shared_prefs databases && cat > shared_prefs/FlutterSharedPreferences.xml'"
adb shell "cat /data/local/tmp/quax.db | run-as $package sh -c 'cat > databases/quax.db'"
echo "RESULT ready"
set +e
timeout 540 maestro test --debug-output "$out/maestro" "$here/open-saved.yaml" 2>&1 | tee "$out/maestro.txt"
status=${PIPESTATUS[0]}
echo "RESULT maestro exit $status, Saved opened $(grep -c 'Tap on "Saved.*COMPLETED' "$out/maestro.txt"), Unfiled shown $(grep -c 'simple tweet.*COMPLETED' "$out/maestro.txt")"
echo "RESULT emulator $(pgrep -f qemu-system > /dev/null && echo alive || echo dead), adb $(timeout 10 adb get-state 2>&1)"
echo "RESULT host: $(sudo dmesg | grep -iE 'segfault|out of memory|oom-kill' | tail -3)"
echo "RESULT app: $(grep -E "FATAL EXCEPTION|Fatal signal|ANR in $package|lowmemorykiller.*$package|lmkd.*$package|Process $package.*died" "$out/logcat.txt" | tail -4)"
timeout 20 adb shell dumpsys meminfo "$package" | grep -m1 "TOTAL PSS"
timeout 20 adb exec-out screencap -p > "$out/last-screen.png"
exit "$status"
