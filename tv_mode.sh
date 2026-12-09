#!/system/bin/sh
# TV mode — Xiaomi Pad 7 (uke / HyperOS)
#
# Polls the DP-1 connector state. On connect: taps the SystemUI "Mirror
# display" popup (after verifying it actually appeared), forces 4K/500dpi,
# disables lid-sleep and auto-brightness, and keeps the internal panel dark
# via a supervised background loop. On disconnect (or on SIGINT/SIGTERM):
# restores everything apply_tv_mode() changed, in reverse.
#
# Safety properties (see README "Safety" section):
#   * Singleton: a second instance refuses to start.
#   * The keep-dark PID is only ever killed after verifying it is alive and
#     its /proc cmdline still belongs to this script — a stale PID file can
#     never make this root script kill an unrelated process.
#   * SIGINT/SIGTERM run the same revert path as a disconnect.
#   * A missing/unreadable DRM node is treated as "unknown", not
#     "disconnected", so a transient sysfs failure cannot blank the panel.
#
# All device paths and constants can be overridden from the environment
# (TV_DRM_STATUS, TV_BL_PATH, TV_TAP_X, ...), which is how tests/ stubs
# the hardware. Defaults are unchanged from the original script.

set -u

DRM_STATUS="${TV_DRM_STATUS:-/sys/class/drm/card0-DP-1/status}"
TAP_X="${TV_TAP_X:-1962}"
TAP_Y="${TV_TAP_Y:-1940}"
POPUP_WAIT="${TV_POPUP_WAIT:-1}"
POPUP_TIMEOUT="${TV_POPUP_TIMEOUT:-10}"
WM_SIZE="${TV_WM_SIZE:-2160x3840}"
WM_DENSITY="${TV_WM_DENSITY:-500}"
BL_PATH="${TV_BL_PATH:-/sys/class/backlight/panel0-backlight/brightness}"
BL_ON_VALUE="${TV_BL_ON_VALUE:-400}"
BL_MODE_ON="${TV_BL_MODE_ON:-1}"
KEEP_DARK_FLAG="${TV_KEEP_DARK_FLAG:-/data/local/tmp/.tv_keep_dark}"
KEEP_DARK_PIDFILE="${TV_KEEP_DARK_PIDFILE:-/data/local/tmp/.tv_keep_dark.pid}"
MAIN_PIDFILE="${TV_MAIN_PIDFILE:-/data/local/tmp/.tv_mode.pid}"
POLL_INTERVAL="${TV_POLL_INTERVAL:-1}"
DRY_RUN="${TV_DRY_RUN:-0}"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- command wrappers (dry-run aware, for tests) ---------------------------
run() {
    if [ "$DRY_RUN" = "1" ]; then log "dry-run: $*"; else "$@"; fi
}
write_bl() { # $1 = brightness value
    if [ "$DRY_RUN" = "1" ]; then log "dry-run: echo $1 > $BL_PATH"; else echo "$1" > "$BL_PATH" 2>/dev/null; fi
}

# --- PID safety -------------------------------------------------------------
# pid_belongs_to_us <pid>: alive, and (when /proc is readable) its cmdline
# mentions this script. Without /proc we fall back to kill -0 only.
pid_belongs_to_us() {
    _pid="$1"
    case "$_pid" in
        ''|*[!0-9]*) return 1 ;;
    esac
    kill -0 "$_pid" 2>/dev/null || return 1
    if [ -r "/proc/$_pid/cmdline" ]; then
        tr '\0' ' ' < "/proc/$_pid/cmdline" 2>/dev/null | grep -q "tv_mode" && return 0
        return 1
    fi
    return 0
}

acquire_singleton() {
    if [ -f "$MAIN_PIDFILE" ]; then
        _old="$(cat "$MAIN_PIDFILE" 2>/dev/null)"
        if pid_belongs_to_us "$_old" && [ "$_old" != "$$" ]; then
            echo "tv_mode.sh already running (pid $_old), refusing to start a second instance" >&2
            exit 1
        fi
        log "removing stale main pidfile (pid ${_old:-?} not running this script)"
        rm -f "$MAIN_PIDFILE"
    fi
    echo $$ > "$MAIN_PIDFILE"
}

# --- connector state ---------------------------------------------------------
# Prints "connected", "disconnected", or "unknown" (node missing/unreadable).
connector_state() {
    _s="$(cat "$DRM_STATUS" 2>/dev/null)" && [ -n "$_s" ] || { echo "unknown"; return; }
    case "$_s" in
        connected) echo "connected" ;;
        *) echo "disconnected" ;;
    esac
}

# --- keep-dark loop ----------------------------------------------------------
start_keep_dark() {
    stop_keep_dark
    touch "$KEEP_DARK_FLAG"
    (
        while [ -f "$KEEP_DARK_FLAG" ]; do
            write_bl 0
            sleep 0.3
        done
    ) &
    echo $! > "$KEEP_DARK_PIDFILE"
    log "keep-dark loop started (pid $(cat "$KEEP_DARK_PIDFILE"))"
}

stop_keep_dark() {
    rm -f "$KEEP_DARK_FLAG"
    if [ -f "$KEEP_DARK_PIDFILE" ]; then
        _pid="$(cat "$KEEP_DARK_PIDFILE" 2>/dev/null)"
        case "$_pid" in
            ''|*[!0-9]*)
                log "keep-dark pidfile invalid ('$_pid'), not killing anything" ;;
            *)
                if pid_belongs_to_us "$_pid"; then
                    kill "$_pid" 2>/dev/null && log "keep-dark loop stopped (pid $_pid)"
                else
                    log "keep-dark pid $_pid is not a live tv_mode process; leaving it alone"
                fi ;;
        esac
        rm -f "$KEEP_DARK_PIDFILE"
    fi
}

# --- popup handling ------------------------------------------------------------
# Wait until the SystemUI popup is visible before tapping. If uiautomator
# is unavailable we fall back to the original fixed-sleep behaviour, but
# we say so in the log instead of tapping blindly and silently.
wait_for_mirror_popup() {
    _deadline=$((POPUP_TIMEOUT))
    _dump="${TV_UI_DUMP:-/data/local/tmp/.tv_ui_dump.xml}"
    while [ "$_deadline" -gt 0 ]; do
        if command -v uiautomator >/dev/null 2>&1; then
            if uiautomator dump "$_dump" >/dev/null 2>&1 && grep -qi "mirror" "$_dump" 2>/dev/null; then
                return 0
            fi
        else
            log "uiautomator not found; falling back to fixed ${POPUP_WAIT}s wait before tap"
            sleep "$POPUP_WAIT"
            return 1
        fi
        sleep 1
        _deadline=$((_deadline - 1))
    done
    return 1
}

apply_tv_mode() {
    log "HDMI connected, waiting for mirror popup (timeout ${POPUP_TIMEOUT}s)"
    if wait_for_mirror_popup; then
        log "mirror popup detected, tapping ($TAP_X,$TAP_Y)"
    else
        log "WARN: mirror popup not confirmed; tapping ($TAP_X,$TAP_Y) anyway"
    fi
    run input tap "$TAP_X" "$TAP_Y"

    log "wm size $WM_SIZE / density $WM_DENSITY"
    run wm size "$WM_SIZE"
    run wm density "$WM_DENSITY"

    log "disabling lid sleep (miui_smart_cover_mode 0)"
    run settings put secure miui_smart_cover_mode 0

    log "disabling auto-brightness (screen_brightness_mode 0)"
    run settings put system screen_brightness_mode 0

    start_keep_dark
}

revert_tv_mode() {
    log "HDMI disconnected, reverting"

    stop_keep_dark

    log "backlight -> $BL_ON_VALUE"
    if [ "$DRY_RUN" = "1" ]; then
        write_bl "$BL_ON_VALUE"
    elif write_bl "$BL_ON_VALUE"; then
        log "  panel restored OK"
    else
        log "  WARN: brightness write failed"
    fi

    log "restoring auto-brightness (screen_brightness_mode $BL_MODE_ON)"
    run settings put system screen_brightness_mode "$BL_MODE_ON"

    log "wm density reset / wm size reset"
    run wm density reset
    run wm size reset

    log "restoring lid sleep (miui_smart_cover_mode 1)"
    run settings put secure miui_smart_cover_mode 1
}

cleanup_and_exit() {
    log "signal received, reverting before exit"
    revert_tv_mode
    rm -f "$MAIN_PIDFILE"
    exit 0
}

acquire_singleton
trap cleanup_and_exit INT TERM

LAST=""
while true; do
    CUR="$(connector_state)"
    if [ "$CUR" = "unknown" ]; then
        log "WARN: cannot read $DRM_STATUS, keeping last state (${LAST:-init})"
        sleep "$POLL_INTERVAL"
        continue
    fi
    if [ "$CUR" != "$LAST" ]; then
        log "state: ${LAST:-init} -> $CUR"
        LAST="$CUR"
        if [ "$CUR" = "connected" ]; then
            apply_tv_mode
        else
            revert_tv_mode
        fi
    fi
    sleep "$POLL_INTERVAL"
done
