#!/bin/sh
set -eu
cd "$(dirname "$0")"
engine="${GODOT:-godot}"
out=build/windows
mkdir -p "$out"
run_checked() {
  "$engine" --headless "$@" >build/latest.log 2>&1 || { cat build/latest.log; exit 1; }
  if grep -E 'SCRIPT ERROR|^ERROR:|^FAIL ' build/latest.log; then exit 1; fi
}
run_checked --import
# Give startup audio time to settle before testing shutdown.
run_checked --quit-after 120
if [ "${SKIP_TESTS:-0}" != 1 ]; then
  for suite in tests/run_tests.tscn tests/run_takeover_tests.tscn tests/run_horror_tests.tscn tests/run_audio_tests.tscn; do
    echo "$suite"
    run_checked "$suite"
    grep 'checks, 0 failed' build/latest.log
  done
fi
run_checked --export-release "Windows Desktop" "$out/EldritchEngineCo.exe"
run_checked --script tests/notices.gd
cp PLAY.txt CREDITS.md "$out"
(git rev-parse HEAD 2>/dev/null || echo "Fleet source archive") > "$out/REVISION.txt"
cd "$out"
zip -q -9 ../EldritchEngineCo-0.8.0-Windows-x64.zip EldritchEngineCo.exe EldritchEngineCo.pck PLAY.txt CREDITS.md Godot-Notices.txt REVISION.txt
unzip -t ../EldritchEngineCo-0.8.0-Windows-x64.zip
