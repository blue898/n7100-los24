#!/vendor/bin/sh
# Settings that no overlay can make, run after every boot; each one is made once.
#
# /vendor/bin/sh sets PATH to /vendor/bin:/vendor/xbin, and /system/bin/settings and /system/bin/pm
# are scripts that run "cmd" from PATH: they would fail without a word. Hence cmd with its path.
log() { echo "n7100-firstboot: $*" > /dev/kmsg; }
cmd() { /system/bin/timeout 30 /system/bin/cmd "$@" 2>/dev/null; }

# Animations at half their length: the GPU doesn't reach 60 frames per second, and shorter
# animations make the phone feel faster. Only on the first boot of a new installation, before the
# setup wizard has been finished, and only a scale that still has Android's default: after that the
# settings belong to the user (Developer options -> Window, Transition and Animator duration scale).
SCALES="window_animation_scale transition_animation_scale animator_duration_scale"
SCALE=0.5
PROVISIONED=$(cmd settings get global device_provisioned)
[ -n "$PROVISIONED" ] || log "settings: no answer"
if [ "$PROVISIONED" = 0 ]; then
    for s in $SCALES; do
        # "null": never set, which Android takes as 1 as well
        case "$(cmd settings get global $s)" in
            null|1|1.0) cmd settings put global $s $SCALE && log "$s $SCALE" || log "$s: failed" ;;
        esac
    done
fi

# Lets the switch in Settings -> System -> Buttons -> Additional buttons (buttons/) store its state.
# The switch itself is off until the user turns it on.
cmd package grant n7100.buttons android.permission.WRITE_SECURE_SETTINGS > /dev/null ||
    log "additional buttons: permission failed"

# Look for known Wi-Fi networks while the screen is off: overlay/WifiResN7100 switches that on, but
# Android also wants this flag, which is off in its code. Only while nobody has set it.
if [ "$(cmd device_config get wifi software_pno_enabled)" = null ]; then
    cmd device_config put wifi software_pno_enabled true
    if [ "$(cmd device_config get wifi software_pno_enabled)" = true ]; then
        log "Wi-Fi scans with the screen off enabled"
    else
        log "Wi-Fi scans with the screen off: failed"
    fi
fi

# No system updater: it asks LineageOS' server, which has no builds for the n7100, and TWRP couldn't
# install what it would download to the encrypted internal storage. Disabled as a whole app, which
# takes its entry out of Settings and ends its weekly check, also where it ran before (its own
# WorkManager state would keep that going). Once per installation, then it's the user's: Settings
# -> Apps -> Updater can enable it again. Done only when the package manager lists it as disabled.
APP=org.lineageos.updater
DONE=n7100_updater_disabled
if [ "$(cmd settings get global $DONE)" = null ]; then
    cmd package disable $APP > /dev/null
    if [ "$(cmd package list packages -d $APP)" = "package:$APP" ]; then
        cmd settings put global $DONE 1 && log "updater disabled" || log "updater disabled, not recorded"
    else
        log "updater: disabling failed"
    fi
fi
