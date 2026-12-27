# LineageOS 24 (Android 17) for the Galaxy Note II (GT-N7100), on mainline Linux

LineageOS 24 running on Linux 7.3.1 with the open-source graphics stack (Mesa lima) on the
Exynos 4412 Prime: no Samsung kernel, no Mali blobs. Samsung's binaries are only used where
there is no open driver: the modem (boot daemon + RIL) and the GPS daemon, both behind HALs
written for this port.

This is a fork of [schlosserleo/n7100-los24](https://github.com/schlosserleo/n7100-los24), where the
port comes from. It adds the S6EVR02 panel, calls with sound, SMS and mobile data with a SIM,
standby with the modem in use, and web pages drawn by the GPU. The changes to the kernel and the
HALs are offered to the original as
[a pull request](https://github.com/schlosserleo/n7100-los24/pull/1). A flash zip for phones with
either panel is in this fork's [Releases](https://github.com/blue898/n7100-los24/releases).

## Status

| | |
|---|---|
| Display, brightness, auto-brightness | works with both Note II panels, EA8061 and S6EVR02 (kernel patches 0132-0134), each with its own device tree. The zip in Releases has a boot image for each, and the installer writes the one for the panel TWRP reports. This fork is tested on an S6EVR02 phone only; the EA8061's support is the original's, with this fork's kernel it is untested. A layer less than 8 pixels wide, or a 16-bit one with odd edges, stopped the display for good until a restart; the GPU draws such frames now (kernel patches 0170 and 0171) |
| GPU | works: Mali-400 MP4 with Mesa lima (OpenGL ES 2), drm_hwcomposer, minigbm. The browser and apps with web views draw pages with it too: Chromium insists on an OpenGL ES 3 context and went back to drawing in software, a shim in front of Mesa's EGL (`device/samsung/n7100/eglshim`) gives it ES 2 |
| Touchscreen, S Pen, touch keys | work; Home wakes the phone. Plugging a charger or a computer into the sleeping phone could leave the touchscreen dead until a restart: a bug in Linux' pin controller driver, fixed by kernel patch 0151. Settings → System → Buttons has options for Home, Back and the recent-apps key (the menu key on Samsung's firmware) |
| Audio | works (WM1811: speaker, headphones, microphone; capture runs at the playback rate of 44.1 kHz); for calls see Modem. Web pages play through OpenSL ES, as AAudio's buffer was too short for this audio HAL and left gaps |
| Wi-Fi, Bluetooth | work (BCM4334); Wi-Fi stays connected in deep sleep and wakes the phone for traffic to it (the stock firmware has no WoWLAN: kernel patches 0121 and 0124 do it with packet filters). If the connection is lost with the screen off, Android wakes the phone for a scan now and then, for a few hours (`device/samsung/n7100/overlay/WifiResN7100`, kernel patch 0150). Samsung built the phone with Wi-Fi modules of Murata and of Semco; each gets its own radio settings (kernel patch 0149), but only Murata's is tested, and Bluetooth has the firmware for that one only. The radio follows the country Android gets from the mobile network (kernel patches 0152-0154, with Samsung's table); before, it kept to Great Britain's channels everywhere. Networks with WPA3 only aren't supported |
| Modem | XMM6262 boots, baseband and IMEI are reported. With a SIM (tested on UMTS, one operator): calls, SMS and mobile data work. Calls have sound through the earpiece and the loudspeaker, with mute and volume: the modem and the codec exchange it directly (kernel patches 0136 and 0137, the radio HAL's requests to the modem), and a service sets the WM1811's mixer (`device/samsung/n7100/callaudio`). It runs in the userdebug `su` domain, as it has no SELinux domain of its own yet. Calls with a headset or over Bluetooth are untested. In deep sleep the HSIC port loses its power and the modem attaches again on wake-up (kernel patches 0128 and 0140); calls, SMS and alarms wake the phone. A suspend that is aborted still makes the modem link disconnect and enumerate again (1 to 2 s), and a series of them can end in a modem reset (20 s to 2 min offline). Untested: MMS, tethering, a long standby; call hold is refused by the test network |
| GPS | the BCM4752 runs and reports NMEA; a fix outdoors is not verified yet |
| Sensors | work: accelerometer, gyroscope, magnetometer, barometer, light, proximity |
| Rear camera | preview, photos up to 2304x1296 and video (software H.264 encoder: about 11 fps at 960x720 through CameraX); continuous autofocus and tap-to-focus (kernel patches 0119 and 0120) |
| Flashlight, camera flash | the flash LED as a torch (quick settings tile, 8 brightness levels); camera apps get it as the torch and as the flash for photos (a continuous light at torch current, no strobe) |
| Front camera | preview, photos and video up to 1280x720 (16:9, fixed focus), through the FIMC-IS ISP with the stock firmware (kernel patches 0107-0112, Martin Jücker's FIMC-IS fixes); colours are warm under room light (`device/samsung/n7100/camera/README.txt`) |
| Charging, battery, standby | work, with deep sleep; the fuel gauge measures the voltage only (battery level, no current or charge counter); a PC port is reported as USB (kernel patch 0139) and charges with 460 mA; with a wall charger the input current goes up in steps, as far as the charger can take it, to 1.8 A at most (kernel patch 0159; tested with one charger - without it Android shows no charging with a wall charger) and stays there when its voltage sags (kernel patch 0161; not tested on a phone yet); the charger may take ten hours for a full charge, as with Samsung's kernel (kernel patch 0160; it stopped after four, too early for a PC port); a full battery that stays on the cable shows 100 % (kernel patch 0168) and is charged again when its voltage has dropped by 50 mV, as with Samsung's kernel (kernel patch 0167; the charging isn't tested on a phone yet; before, it wasn't charged again and showed 99 or 98 %); when the cable is unplugged the level starts at 100 % and goes down from there (kernel patch 0169); the battery level isn't updated while the phone sleeps; a cable plugged into the switched-off phone boots Android (no charger UI), a reboot with a cable attached goes straight back to Android (kernel patch 0143) |
| Battery temperature | measured with the battery's own sensor (kernel patches 0162-0166); before, Android always said 22 °C. The phone stops charging at 60 °C (until 40 °C) and at -5 °C (until 0 °C), as Samsung's kernel does, and charges with half of the current from 45 °C on; it runs from the cable meanwhile. The lock screen says that charging is on hold, and a notification gives the reason and the temperature, in the phone's language (41 languages, English for all others). Android switches the phone off at 68 °C. The temperature and the notification are tested on a phone, the stop itself only in a simulation |
| Notification LED | works: notifications (with the screen off, as LineageOS does it) and the battery state, in colour; the LED blinks by itself, also in deep sleep |
| Vibration | works, with the amplitude Android asks for (kernel patch 0138: at full strength the PWM was a constant level and the motor didn't move) |
| USB | adb, file transfer (MTP/PTP over FunctionFS) and the USB settings (kernel patch 0106 gives Android its gadget state); the phone stays awake while a computer uses it (kernel patch 0118). A cable wakes the phone, the computer sees it also when the cable is plugged in while it's awake (kernel patches 0155-0157), and the screen comes on (Settings → Display → Wake on plug). After a reboot with the cable in, the computer sees the phone as soon as Android is up (kernel patch 0158) |
| Screen mirroring | scrcpy works (video and audio over adb) |
| USB OTG | implemented (role switch through the MAX77693 MUIC, 5 V boost), untested |
| NFC | not possible: the PN544 is an HCI chip, Android's NFC stack only speaks NCI |
| Hardware video decoding | H.264 up to 1080p30 on the MFC v5, through v4l2_codec2 (Codec2) with a decoder for it; FIMC converts its tiled frames. Other codecs and all encoders are software |
| Security | SELinux enforcing, file-based encryption (Adiantum: the Cortex-A9 has no AES instructions) |
| Recovery | TWRP. The original has a LineageOS recovery on the same kernel, for phones with the EA8061 panel only; see [Installing](#lineageos-recovery) |

CPU at 1.6 GHz (Prime operating points), GPU at 533 MHz, schedutil, a power HAL that raises
CPU/GPU/memory bus floors on touch and app launches, 1 GB of zram swap (lz4).

The bootloader's logo stays on the screen until the boot animation (kernel patches 0145 and
0146). exynos-drm can keep a reserve of cleared display buffers for reuse (kernel patch 0144,
`/sys/module/exynosdrm/parameters/gem_pool`, off by default; `n7100-voice.sh` sets it to 8).

The display controller (FIMD) composes the screen from hardware planes but can't scale them, so
the wallpaper is kept at the screen's height: a 1440x1280 crop of LineageOS' default, no zoom
behind the shade and the app drawer, and the image wallpaper drawn to fill the display
(`patches/frameworks_base-imagewallpaper-fill-display.patch`). A scaled wallpaper sent every frame
with it on screen to GPU composition, on top of the apps' own rendering.

Lists that are scrolled past their end are scaled, not bent by Android's stretch shader
(`config_avoidGfxAccel` in the framework overlay): the Mali-400's fragment processor computes with
16-bit floats, and the shader left text jagged. A new installation starts with the three animation
scales at 0.5 (`device/samsung/n7100/firstboot`); Developer options has them.

### Known problems

- The lock screen sometimes stops halfway when a swipe up is short. Switch the screen off and on
  and swipe further (about 6 cm). Android starts to unlock at 15 % of the way and finishes at 30 %;
  a finger lifted in between can leave it there.
- The modem can be offline for 20 s to 2 min after a series of aborted suspends (see Modem).
- The phone reacts slowly for the first seconds after a wake-up from deep sleep.
- After a lost connection the first attempts to connect to Wi-Fi can fail; a later one, some seconds
  after them, works. The cause isn't known yet. The kernel log has what the radio's firmware says
  about it (kernel patch 0148): `adb logcat -b kernel -d | grep brcmfmac`, with USB debugging on.
  It has no network names or addresses in these lines.
- Interface animations reach about 40 frames per second, and YouTube's VP9 videos are decoded in
  software.
- There is no system updater in the settings (`device/samsung/n7100/firstboot` disables it once,
  Settings → Apps → Updater can enable it again): LineageOS' server has no builds for the n7100. Updates are in this fork's Releases and need TWRP;
  Watch → Custom → Releases on GitHub tells you about them.

## Installing

Needs the stock bootloader (sboot) and
[TWRP](https://dl.twrp.me/n7100/) in the recovery partition (3.7.0 tested); the
partition table stays Samsung's. Make a backup first (TWRP → Backup, with EFS) and keep it on a
computer.

1. Download `lineage-24.0-<date>-UNOFFICIAL-n7100-blue898.zip` from
   [Releases](https://github.com/blue898/n7100-los24/releases) and compare its SHA-256.
2. Boot TWRP (Volume Up + Home + Power).
3. In TWRP: Advanced → ADB Sideload. Leave "Wipe Dalvik Cache" and "Wipe Cache" unticked (there is
   no need for them, and they are untested) and swipe. On the computer: `adb sideload <zip>`. adb can
   stop before 100 % (here at 47 % and 93 %) with "failed to read command" or the like; that is
   normal, what counts is TWRP's own log.
4. Reboot. The first boot of a new installation takes about 8 minutes.

**Without a computer: from a microSD card.** Copy the zip to a card (FAT32). In TWRP: Install →
Select Storage → Micro SD card, tap the zip and swipe. Don't wipe the cache or Dalvik cache
afterwards, just reboot. The zip has to be on the card, not in the phone's internal storage: with
LineageOS 24 on the phone TWRP can't read that, and a new installation erases it. The installer
supports this, but nobody has tried it with this zip on a phone yet.

With LineageOS 24 on the phone TWRP shows "Failed to mount '/data'", "Failed to mount '/cache'" and
"Unable to mount storage" in red, also while it wipes the system. That's normal: it can't read
partitions formatted by Android 17. What matters is an `ERROR` line of the installer.

**Coming from stock or LineageOS 21 the zip erases the phone**: it clears /data (apps, settings,
photos and files in the internal storage) and /metadata, and Android formats and encrypts them on
first boot. That's why such an installation is refused from a zip in the internal storage. An
update of LineageOS 24 for the n7100, the original's as well, keeps the data.

To start afresh from LineageOS 24, too, wipe the system before step 3: Wipe → Advanced Wipe, tick
System only, swipe. The installer then finds no LineageOS 24 and clears the data as above. This is
tested on a phone; coming from stock or LineageOS 21 takes the same path, but is untested.

The installer checks the model, the panel, the partitions and the zip before it writes anything,
and reads back what it has written. If it doesn't recognise the panel it stops; its message says
how to name the panel. If the installation is interrupted, install again before rebooting.

No GApps are included.

### LineageOS recovery

**Keep TWRP with this fork.** The recovery image in the original's releases has a kernel for the
EA8061 panel only, so an S6EVR02 stays black with it, and it refuses this fork's zips, which aren't
signed with the original's key. This fork has no recovery image. What follows is about the
original's:

With the ROM installed, `lineage-24.0-<date>-recovery-n7100.img` can replace TWRP: flash it to
the recovery partition from TWRP (Install → Install Image → Recovery) or with Heimdall
(`heimdall flash --RECOVERY <img>`). It installs zips with `adb sideload` (Apply update → Apply
from ADB), checks their signature and reboots; there are no backups and no file manager.

The recovery partition has 8 MiB: enough for the kernel, not for the recovery ramdisk next to it.
So the image holds the kernel and a small loader (`device/samsung/n7100/recovery/loader.c`), and
the ramdisk is in the vendor partition (`/vendor/etc/recovery/ramdisk.cpio`), where the loader
unpacks it from. It only works with this ROM installed, and every later zip of the ROM updates
it; a TWRP in the recovery partition stays.

## Building

Linux (or WSL2) with the usual LineageOS build requirements, clang/lld for the kernel, Rust with
the `armv7-unknown-linux-musleabihf` target for n7100tool.

```bash
# 1. Samsung blobs and firmware, from LineageOS 21 for the n7100 and the stock N7100XXUFNE1 system
#    (a TWRP backup or an unpacked /system); checked against device/samsung/n7100/proprietary/blobs.sha1
tools/extract-blobs.sh 21.0-20250120-HTML6405-n7100.zip <stock system>

# 2. Kernel: Linux 7.3.1 + kernel/patches, into device/samsung/n7100/prebuilt
#    (kernel/zImage-dtb for the EA8061 panel, kernel/zImage-dtb-s6evr02 for the S6EVR02)
git clone -b v7.3.1 --depth 1 https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git
tools/build-kernel.sh linux

# 3. LineageOS 24 (lineage-24.0): applies patches/, builds, packages the flash zip into out/
repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs && repo sync
tools/build-android.sh <lineage tree> out
```

`tools/build-android.sh` doesn't include the call audio service, the charging notification, the EGL
shim and the S6EVR02's boot image yet. The zip in Releases is made without building Android: `tools/repack-release.sh` takes the
images of the original's release of 2026-11-04 and replaces the kernel with its modules and the
files listed in `tools/repack/vendor-files.txt`. The system image stays as it is.

```bash
tools/repack/build-payload.sh <ndk r28c> <tinyalsa> payload   # the other binaries: see the script
BUILD_TOOLS=<sdk build-tools> TESTKEY=<AOSP's testkey> \
    tools/repack-release.sh lineage-24.0-20261104-UNOFFICIAL-n7100.zip payload out.zip
```

`N7100_DEVELOPMENT=true tools/build-android.sh ...` builds a debuggable userdebug that authorises
the adb key in `device/samsung/n7100/adb_keys` (not in the repository) and stays awake;
`tools/twrp-flash.sh` writes the images over adb from TWRP.

## Layout

- `kernel/` — `base.config` (postmarketOS' linux-postmarketos-exynos4), the Android and device
  fragments, and the patch series on top of v7.3.1: device tree, display panels, sensor hub,
  touch, S Pen, charger, modem (Samsung's modem_if ported), USB, and fixes.
- `device/samsung/n7100/` — the LineageOS device tree, including the HALs written for this port:
  radio (AIDL host for Samsung's libsec-ril), GNSS (around Samsung's legacy GPS HAL and gpsd),
  camera (from AOSP's external camera HAL), power, sensors, lights, vibrator, and the call audio
  service, the charging notification and the EGL shim. Each has its notes. The notification's texts
  are in `charging/app/res/values-*`; corrections by native speakers are welcome.
- `patches/` — changes to LineageOS repositories (`external/minigbm`, `external/v4l2_codec2`,
  `frameworks/av`, `packages/modules/Connectivity`, `vendor/aospext`); `patches/development/` only
  for development builds.
- `tools/` — extracting blobs, building, the flash zip, `tools/repack/` for the zip in Releases;
  `tools/development/` debugging aids.
- `n7100tool/` — keeps the hardware watchdog fed.

## Credits

The mainline Exynos 4 work this builds on, in particular by Artur Weber, Henrik Grimler, Simon
Shields, Martin Jücker and the postmarketOS community; LineageOS and AOSP; GloDroid's aospext,
drm_hwcomposer and minigbm; Mesa's lima driver.

## License

The kernel patches are GPL-2.0 like the kernel. The device tree and tools are Apache-2.0 unless a
file says otherwise. Samsung's binaries are not part of this repository; the flash zip has them, as
the original's release does, and they stay Samsung's.
