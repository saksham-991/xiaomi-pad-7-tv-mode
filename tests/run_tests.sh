#!/bin/sh
# Stubbed integration test for tv_mode.sh — no device, no root needed.
# Usage: sh tests/run_tests.sh
set -u
cd "$(dirname "$0")/.." || exit 1

T="$(mktemp -d ./tests/.tmp.XXXXXX)"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/bin"
export CALLLOG="$T/calls.log"
: > "$CALLLOG"

for cmd in settings wm input; do
    printf '#!/bin/sh\necho "%s $@" >> "$CALLLOG"\n' "$cmd" > "$T/bin/$cmd"
    chmod +x "$T/bin/$cmd"
done
cat > "$T/bin/uiautomator" <<'EOF'
#!/bin/sh
echo "uiautomator $@" >> "$CALLLOG"
case "$1" in
    dump) printf '<?xml version="1.0"?><node text="Mirror display"/>' > "$2" ;;
esac
exit 0
EOF
chmod +x "$T/bin/uiautomator"

export PATH="$T/bin:$PATH"
export TV_DRM_STATUS="$T/drm_status"
export TV_BL_PATH="$T/brightness"
export TV_KEEP_DARK_FLAG="$T/keep_dark.flag"
export TV_KEEP_DARK_PIDFILE="$T/keep_dark.pid"
export TV_MAIN_PIDFILE="$T/tv_mode.pid"
export TV_UI_DUMP="$T/ui.xml"
export TV_POLL_INTERVAL=1
export TV_POPUP_TIMEOUT=5
echo 400 > "$TV_BL_PATH"

fail() { echo "FAIL: $*" >&2; echo "--- calls.log ---"; cat "$CALLLOG"; exit 1; }

echo "disconnected" > "$TV_DRM_STATUS"
sh ./tv_mode.sh > "$T/run.log" 2>&1 &
MAIN=$!
sleep 2
kill -0 "$MAIN" 2>/dev/null || fail "script died on startup"

echo "connected" > "$TV_DRM_STATUS"
sleep 3
grep -q "input tap 1962 1940" "$CALLLOG" || fail "mirror tap not issued after popup"
grep -q "settings put system screen_brightness_mode 0" "$CALLLOG" || fail "auto-brightness not disabled on connect"
grep -q "settings put secure miui_smart_cover_mode 0" "$CALLLOG" || fail "lid sleep not disabled on connect"

# A second instance must refuse to start (singleton).
if TV_POPUP_TIMEOUT=1 timeout 3 sh ./tv_mode.sh >> "$T/run.log" 2>&1; then
    fail "second instance was allowed to start"
fi

echo "disconnected" > "$TV_DRM_STATUS"
sleep 3
grep -q "settings put system screen_brightness_mode 1" "$CALLLOG" || fail "auto-brightness not restored on disconnect (revert incomplete)"
grep -q "wm size reset" "$CALLLOG" || fail "wm size not reset on disconnect"
grep -q "settings put secure miui_smart_cover_mode 1" "$CALLLOG" || fail "lid sleep not restored on disconnect"

# SIGTERM must run the same revert path, not orphan the keep-dark loop.
kill -TERM "$MAIN"
wait "$MAIN" 2>/dev/null
[ ! -f "$TV_MAIN_PIDFILE" ] || fail "pidfile left behind after SIGTERM"
[ ! -f "$TV_KEEP_DARK_PIDFILE" ] || fail "keep-dark pidfile left behind after SIGTERM"

# Stale pidfile pointing at an unrelated live process must never be killed:
# start a sleep, forge both pidfiles with its pid, run briefly, check alive.
sleep 30 &
SLEEPER=$!
echo "$SLEEPER" > "$TV_MAIN_PIDFILE"
echo "$SLEEPER" > "$TV_KEEP_DARK_PIDFILE"
echo "disconnected" > "$TV_DRM_STATUS"
TV_POPUP_TIMEOUT=1 timeout 4 sh ./tv_mode.sh > "$T/run2.log" 2>&1 &
sleep 2
kill -0 "$SLEEPER" 2>/dev/null || fail "unrelated process was killed via forged pidfile"
grep -q "not a live tv_mode process\|removing stale" "$T/run2.log" || { echo "--- run2.log ---"; cat "$T/run2.log"; fail "stale pidfile was not recognised"; }
kill "$SLEEPER" 2>/dev/null
wait 2>/dev/null

echo "PASS: tv_mode.sh state machine, revert symmetry, singleton, stale-pid safety"
