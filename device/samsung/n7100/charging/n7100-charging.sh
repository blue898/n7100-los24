#!/vendor/bin/sh
# Tells the user why the phone doesn't charge: the kernel stops when the battery is too cold or too
# hot, and Android only says that charging is on hold, without the reason.
#
# As a service (without arguments) this is n7100-charging, which runs this script again for each
# change: cold|hot|none <temperature> show|update|clear. The notification itself comes from a small
# app (app/), so that it's in the language of the phone.
#
# cmd with its path, see n7100-firstboot.sh.
log() { echo "n7100-charging: $*" > /dev/kmsg; }
cmd() { /system/bin/timeout 30 /system/bin/cmd "$@" 2>/dev/null; }
APP=n7100.charging

[ $# != 0 ] || exec /vendor/bin/n7100-charging /vendor/bin/n7100-charging.sh 2> /dev/kmsg

# Apps have to ask before they may show notifications, but this one has no screen to ask on. Once
# per installation; who turns the notifications off in the settings gets rid of them.
DONE=n7100_charging_notification
if [ "$1" != none ]; then
    case "$(cmd settings get global $DONE)" in
        null)
            if cmd package grant $APP android.permission.POST_NOTIFICATIONS > /dev/null; then
                cmd settings put global $DONE 1 || log "notification permission: not recorded"
            else
                log "notification permission: failed"
            fi ;;
        "") log "settings: no answer"; exit 1 ;;
    esac
fi

reason=$1; temp=$2; what=$3
set -- --es reason "$reason"
[ -z "$temp" ] || set -- "$@" --ei temp "$temp"
[ "$what" != update ] || set -- "$@" --ez update true
# the app answers with 1
case "$(cmd activity broadcast --user current --receiver-foreground --include-stopped-packages \
        -n $APP/.ChargingReceiver "$@")" in
    *"result=1"*) [ "$what" = update ] || log "battery: $reason $temp" ;;
    *) exit 1 ;;
esac
