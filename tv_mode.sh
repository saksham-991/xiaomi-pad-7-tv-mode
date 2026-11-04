#!/system/bin/sh
# TV mode — Xiaomi Pad 7

set -u

DRM_STATUS="/sys/class/drm/card0-DP-1/status"
TAP_X=1962
TAP_Y=1940
POPUP_WAIT=2
WM_SIZE="2160x3840"
WM_DENSITY=500
BL_PATH="/sys/class/backlight/panel0-backlight/brightness"
BL_ON_VALUE=400
KEEP_DARK_FLAG="/data/local/tmp/.tv_keep_dark"
KEEP_DARK_PIDFILE="/data/local/tmp/.tv_keep_dark.pid"
POLL_INTERVAL=1

log() { echo "[$(date '+%H:%M:%S')] $*"; }
is_connected() { [ "$(cat "$DRM_STATUS" 2>/dev/null)" = "connected" ]; }

start_keep_dark() {
    stop_keep_dark
    touch "$KEEP_DARK_FLAG"
    (
        while [ -f "$KEEP_DARK_FLAG" ]; do
            echo 0 > "$BL_PATH" 2>/dev/null
            sleep 0.3
        done
    ) &
    echo $! > "$KEEP_DARK_PIDFILE"
    log "keep-dark loop started (pid $(cat "$KEEP_DARK_PIDFILE"))"
}

stop_keep_dark() {
    rm -f "$KEEP_DARK_FLAG"
    if [ -f "$KEEP_DARK_PIDFILE" ]; then
        kill "$(cat "$KEEP_DARK_PIDFILE")" 2>/dev/null
        rm -f "$KEEP_DARK_PIDFILE"
    fi
    log "keep-dark loop stopped"
}

apply_tv_mode() {
    log "HDMI connected, waiting ${POPUP_WAIT}s"
    sleep "$POPUP_WAIT"

    log "tap mirror ($TAP_X,$TAP_Y)"
    input tap "$TAP_X" "$TAP_Y"

    log "wm size $WM_SIZE / density $WM_DENSITY"
    wm size "$WM_SIZE"
    wm density "$WM_DENSITY"

    log "disabling lid sleep (miui_smart_cover_mode 0)"
    settings put secure miui_smart_cover_mode 0

    # Turn OFF auto-brightness
    settings put system screen_brightness_mode 0

    # Start the keep-dark loop
    start_keep_dark
}

revert_tv_mode() {
    log "HDMI disconnected, reverting"

    stop_keep_dark

    log "backlight -> $BL_ON_VALUE"
    echo "$BL_ON_VALUE" > "$BL_PATH" 2>/dev/null \
        && log "  panel restored OK" || log "  WARN: write failed"

    log "wm density reset / wm size reset"
    wm density reset
    wm size reset

    log "restoring lid sleep (miui_smart_cover_mode 1)"
    settings put secure miui_smart_cover_mode 1
}

LAST=""
while true; do
    if is_connected; then CUR="connected"; else CUR="disconnected"; fi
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
