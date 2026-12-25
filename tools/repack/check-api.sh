#!/bin/bash
# Does the framework have all the methods and fields of Android that an app uses? For an app that is
# compiled against hand-written stubs: a mistake there would only show up on the phone. Compares
# names, types and whether they are part of the public API. Classes of java.* aren't looked at,
# javac has checked those against the JDK.
# usage: tools/repack/check-api.sh <dexdump> <classes.dex> <framework jar>...
set -Eeuo pipefail
[ $# -ge 3 ] || { sed -n '2,/^set /{/^set /d;s/^# \?//;p}' "$0"; exit 1; }
DEXDUMP=$1; DEX=$2; shift 2
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# "Landroid/app/Notification$Builder;.build:()Landroid/app/Notification;"
"$DEXDUMP" -d "$DEX" 2> /dev/null | sed -nE \
    's/.*(invoke|[si](get|put))[^ ]* .*[ ,](Landroid\/[^ ]*;\.[^ ]*) \/\/ (method|field)@.*/\3/p' | sort -u > "$T/uses"
[ -s "$T/uses" ] || { echo "check-api: $DEX uses nothing of Android?" >&2; exit 1; }
sed 's/;\..*/;/' "$T/uses" | sort -u > "$T/classes"

for jar; do
    "$DEXDUMP" "$jar" 2> /dev/null | awk -v q="'" -v classes="$T/classes" '
        BEGIN { FS = q; while ((getline c < classes) > 0) want[c] = 1 }
        /^  Class descriptor/ { on = $2 in want; class = $2; next }
        !on { next }
        /^      name  / { name = $2 }
        /^      type  / { type = $2 }
        /^      access / { print class "." name ":" type (/PUBLIC/ ? "" : " not public") }
        /^      hiddenapi / && !/SDK/ { print class "." name ":" type " hidden" }'
done | sort -u > "$T/has"
[ -s "$T/has" ] || { echo "check-api: can't read the framework" >&2; exit 1; }
missing=$(comm -23 "$T/uses" "$T/has"; grep -E ' (not public|hidden)$' "$T/has" | grep -F -f <(sed 's/$/ /' "$T/uses") || true)
[ -z "$missing" ] || { echo "check-api: not in the framework or not for apps:" >&2; echo "$missing" >&2; exit 1; }
echo "check-api: $(wc -l < "$T/uses") methods and fields of Android, all there"
