#!/vendor/bin/sh
# Settings that no overlay can make, run after every boot; each one is made once.
log() { echo "n7100-firstboot: $*" > /dev/kmsg; }
settings() { /system/bin/timeout 30 /system/bin/settings "$@" 2>/dev/null; }

# Animations at half their length: the GPU doesn't reach 60 frames per second, and shorter
# animations make the phone feel faster. Only on the first boot of a new installation, before the
# setup wizard has been finished, and only a scale that still has Android's default: after that the
# settings belong to the user (Developer options -> Window, Transition and Animator duration scale).
SCALES="window_animation_scale transition_animation_scale animator_duration_scale"
SCALE=0.5
if [ "$(settings get global device_provisioned)" = 0 ]; then
    for s in $SCALES; do
        # "null": never set, which Android takes as 1 as well
        case "$(settings get global $s)" in
            null|1|1.0) settings put global $s $SCALE && log "$s $SCALE" || log "$s: failed" ;;
        esac
    done
fi

# No system updater: it asks LineageOS' server, which has no builds for the n7100, and TWRP couldn't
# install what it would download to the encrypted internal storage. Disabled as a whole app, which
# takes its entry out of Settings and ends its weekly check, also where it ran before (its own
# WorkManager state would keep that going). Once per installation, then it's the user's: Settings
# -> Apps -> Updater can enable it again.
DONE=n7100_updater_disabled
if [ "$(settings get global $DONE)" = null ]; then
    if /system/bin/timeout 30 /system/bin/pm disable org.lineageos.updater > /dev/null 2>&1; then
        settings put global $DONE 1 && log "updater disabled" || log "updater disabled, not recorded"
    else
        log "updater: pm disable failed"
    fi
fi
