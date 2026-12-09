# Xiaomi Pad 7 HDMI TV Mode

Turn a rooted Xiaomi Pad 7 (HyperOS) into a dock-PC: plug in a USB-C
monitor and the tablet mirrors to it at 4K, lid-sleep is bypassed, and the
internal panel is kept dark. Unplug and everything reverts.

This is a device-specific workaround for one tablet on one ROM. It is not a
generic Android/HDMI daemon.

## What it does

On connect (`/sys/class/drm/card0-DP-1/status` reads `connected`):

1. Waits (up to `TV_POPUP_TIMEOUT`, default 10s) for the SystemUI
   "Mirror display" popup to actually appear — verified via
   `uiautomator dump` — then taps it. If the popup cannot be confirmed it
   logs a warning and taps anyway after the timeout (the original
   behaviour), so a slow popup no longer gets a blind tap at fixed
   coordinates in the common case.
2. Forces `2160x3840` at density `500` (`wm size` / `wm density`).
3. Disables HyperOS lid-sleep: `settings put secure miui_smart_cover_mode 0`.
4. Disables auto-brightness (`screen_brightness_mode 0`) and starts a
   keep-dark loop writing `0` to the panel backlight every 300 ms.
   (Writing `0` once is not enough: BrightnessService restores it to `8`
   during `wm size` changes — observed on HyperOS.)

On disconnect — or on SIGINT/SIGTERM — it reverses all of the above:
keep-dark stopped, backlight restored to `BL_ON_VALUE`, auto-brightness
restored (`screen_brightness_mode 1`), `wm size reset` / `wm density reset`,
lid-sleep setting restored to `1`.

## Safety properties

- **Singleton:** a second instance refuses to start while the first is alive.
- **PID safety:** the keep-dark PID from the pidfile is killed only after
  checking the PID is alive *and* its `/proc/<pid>/cmdline` still belongs
  to this script. A stale pidfile (reboot, reinstall, PID reuse) can no
  longer make this root script kill an unrelated process.
- **Signal cleanup:** SIGINT/SIGTERM run the same revert path as a cable
  disconnect instead of orphaning the keep-dark loop.
- **Unknown ≠ disconnected:** if the DRM sysfs node is missing/unreadable
  the script keeps the last known state instead of "reverting" on a
  transient read failure.

## Configuration

Device-specific constants are at the top of `tv_mode.sh` and can be
overridden from the environment (`TV_DRM_STATUS`, `TV_TAP_X`, `TV_WM_SIZE`,
`TV_WM_DENSITY`, `TV_BL_PATH`, …). Defaults:

```sh
DRM_STATUS="/sys/class/drm/card0-DP-1/status"
TAP_X=1962            # Mirror button centre, Pad 7 native 2136x3200 panel
TAP_Y=1940
WM_SIZE="2160x3840"
WM_DENSITY=500
BL_PATH="/sys/class/backlight/panel0-backlight/brightness"
BL_ON_VALUE=400
POLL_INTERVAL=1       # inotify does not work on this sysfs node; poll instead
```

Porting to another device means changing at least `TAP_X/TAP_Y`
(find them with `uiautomator dump`), `DRM_STATUS` (e.g. `card0-HDMI-A-1`
elsewhere), and possibly the `miui_smart_cover_mode` setting, which does
not exist off Xiaomi firmware.

## Install

```bash
adb push tv_mode.sh /data/local/tmp/
adb shell su -c "nohup sh /data/local/tmp/tv_mode.sh > /data/local/tmp/tv_mode.log 2>&1 &"
```

## Recovery (adb shell, if the panel stays black)

```bash
wm size reset
wm density reset
settings put secure miui_smart_cover_mode 1
settings put system screen_brightness_mode 1
echo 400 > /sys/class/backlight/panel0-backlight/brightness
pkill -f tv_mode.sh   # stop the keep-dark loop if it is still running
```

## Tests

`tests/run_tests.sh` exercises the full state machine on any Linux box
with stubbed `settings`/`wm`/`input`/`uiautomator` binaries and fake
sysfs files — no device or root needed. It covers connect/disconnect,
revert symmetry (including the brightness-mode restore), the singleton
guard, SIGTERM cleanup, and forged/stale PID-file safety.

```bash
sh tests/run_tests.sh    # prints PASS on success
```
