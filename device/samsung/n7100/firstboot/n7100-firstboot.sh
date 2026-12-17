#!/vendor/bin/sh
# Settings that a new installation starts with and that no overlay can set.
#
# Animations at half their length: the GPU doesn't reach 60 frames per second, and shorter
# animations make the phone feel faster. Only on the first boot, before the setup wizard has been
# finished, and only a scale that still has Android's default: after that the settings belong to
# the user (Developer options -> Window, Transition and Animator duration scale). An update of an
# installation that is in use changes nothing.
SCALES="window_animation_scale transition_animation_scale animator_duration_scale"
SCALE=0.5
log() { echo "n7100-firstboot: $*" > /dev/kmsg; }
settings() { /system/bin/timeout 30 /system/bin/settings "$@" 2>/dev/null; }

[ "$(settings get global device_provisioned)" = 0 ] || exit 0
for s in $SCALES; do
    # "null": never set, which Android takes as 1 as well
    case "$(settings get global $s)" in
        null|1|1.0) settings put global $s $SCALE && log "$s $SCALE" || log "$s: failed" ;;
    esac
done
