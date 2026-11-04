# Xiaomi Pad 7 HDMI TV Mode

Turn a rooted Xiaomi Pad 7 (HyperOS) into a Dock-PC. 


## What this does
After plugging a monitor to the DisplayPort(usb-c) in the tablet, this script automatically does the following:
1. Detects whether the display is connected ( on `card0-DP-1` ).
2. Clicks the "Mirror Display" button in SystemUI pop-up.
3. Forces a 4K resolution (`2160x3840`) and density (`500`).
4. Bypasses HyperOS's lid sleep behavior using the proprietary `miui_smart_cover_mode` setting so that you can close the lid and still use it like a dock-pc.
5. Kills the internal tablet screen (while keeping HDMI alive) so you can use it on External Monitor. (sets tablet's built-in screen brightness to zero)

Unplugging the DP(usb-c) cable reverts everything back to normal instantly.

## How it works
This script required digging into HyperOS and the Qualcomm DRM subsystem. Here are the specific hurdles solved:

- **The Display Trigger:** Monitored `/sys/class/drm/card0-DP-1/status`. (Note: inotify does not work on this sysfs node, so a 1s polling loop is used).
- **The Mirror Tap:** Hardcoded the `uiautomator` bounds for the mirror button at `1962, 1940` (specific to the Pad 7's 2136x3200 screen).
- **The Lid Bypass:** Simply inhibiting the `SW_LID` input device (`/dev/input/event6`) fails because HyperOS overrides it. The actual fix was forcing `settings put secure miui_smart_cover_mode 0`. 
- **The Brightness Lock:** Writing `0` to `/sys/class/backlight/panel0-backlight/brightness` gets instantly overwritten by Android's BrightnessService to `8` during `wm size` changes. The script solves this by disabling auto-brightness and running a background "keep-dark" loop that aggressively writes `0` every 300ms.

## Important: Device Specific
This script is hardcoded for the **Xiaomi Pad 7 (uke)** on HyperOS. 
If you port this to another device, you must change:
- `TAP_X` and `TAP_Y` (use `uiautomator dump` to find your mirror button).
- `DRM_STATUS` (might be `card0-HDMI-A-1` on other devices).
- The `miui_smart_cover_mode` setting (may not exist on non-Xiaomi devices).

## Installation
1. Clone this repo.
2. Push the script: `adb push tv_mode.sh /data/local/tmp/`
3. Run it: `adb shell su -c "nohup sh /data/local/tmp/tv_mode.sh > /data/local/tmp/tv_mode.log 2>&1 &"`

> Or just go into this repo's files , click tv_mode.sh , Download the raw_file and adb push it in /data/local/tmp then run the above command(3rd step).
## Recovery (If screen goes black and won't turn on) (in adb shell)
```bash
wm size reset
wm density reset
settings put secure miui_smart_cover_mode 1
echo 400 > /sys/class/backlight/panel0-backlight/brightness
```

Actual Variables:-

```sh
#!/system/bin/sh
# TV mode — Xiaomi Pad 7 (uke / HyperOS)

# ==========================================
# CONFIGURATION (Xiaomi Pad 7 Specific)
# ==========================================
DRM_STATUS="/sys/class/drm/card0-DP-1/status"
TAP_X=1962
TAP_Y=1940
WM_SIZE="2160x3840"
WM_DENSITY=400
BL_PATH="/sys/class/backlight/panel0-backlight/brightness"
BL_ON_VALUE=400
MIUI_COVER_SETTING="miui_smart_cover_mode"
# ==========================================
```

For custom resolution or density(dpi), you can change these variables in the tv_mode.sh to fit your needs.
