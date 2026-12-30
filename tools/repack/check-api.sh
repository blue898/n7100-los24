#!/bin/bash
# Does the framework have all the methods and fields of Android that an app uses? For an app that is
# compiled against hand-written stubs: a mistake there would only show up on the phone. Compares
# names, types and whether they are part of the public API. Classes of java.* aren't looked at,
# javac has checked those against the JDK.
# usage: tools/repack/check-api.sh <dexdump> <classes.dex> <framework jar>...
# environment: BASE=Landroid/view/View; for a class that extends one of Android's: what it calls on
#   itself is looked up in that class, and may be protected there
# HIDDEN=<file> for an app that also runs in the system server: what it uses there that isn't for
#   apps, one per line and written as below. Classes of com.android.* are looked at, too.
set -Eeuo pipefail
[ $# -ge 3 ] || { sed -n '2,/^set /{/^set /d;s/^# \?//;p}' "$0"; exit 1; }
DEXDUMP=$1; DEX=$2; shift 2
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# "Landroid/app/Notification$Builder;.build:()Landroid/app/Notification;"
"$DEXDUMP" -d "$DEX" 2> /dev/null | sed -nE \
    's/.*(invoke|[si](get|put))[^ ]* .*[ ,](L'"${HIDDEN:+(com\/)?}"'android\/[^ ]*;\.[^ ]*) \/\/ (method|field)@.*/\3/p' | sort -u > "$T/uses"
if [ -n "${BASE:-}" ]; then
    "$DEXDUMP" -d "$DEX" 2> /dev/null |
        sed -nE '/;\.<init>:/d; /[ ,]Landroid\/[^ ]*;\./d; s/.*invoke[^ ]* .*[ ,]L[^ ;]*;(\.[^ ]*) \/\/ method@.*/\1/p' | sort -u > "$T/own"
    [ -s "$T/own" ] || { echo "check-api: $DEX calls nothing of $BASE?" >&2; exit 1; }
    sed "s#^#$BASE#" "$T/own" | sort -u - "$T/uses" -o "$T/uses"
fi
[ -s "$T/uses" ] || { echo "check-api: $DEX uses nothing of Android?" >&2; exit 1; }
sed 's/;\..*/;/' "$T/uses" | sort -u > "$T/classes"
# what a class calls of the one it extends may be protected
"$DEXDUMP" -d "$DEX" 2> /dev/null | sed -nE \
    's/.*invoke-super[^ ]* .*[ ,](Landroid\/[^ ]*;\.[^ ]*) \/\/ method@.*/\1/p' | sort -u > "$T/super"

for jar; do
    "$DEXDUMP" "$jar" 2> /dev/null | awk -v q="'" -v classes="$T/classes" -v base="${BASE:-}" -v super="$T/super" '
        BEGIN {
            FS = q
            while ((getline c < classes) > 0) want[c] = 1
            while ((getline c < super) > 0) up[c] = 1
        }
        /^  Class descriptor/ { on = $2 in want; class = $2; next }
        !on { next }
        /^      name  / { name = $2 }
        /^      type  / { type = $2 }
        /^      access / {
            m = class "." name ":" type
            print m (/PUBLIC/ || (class == base || m in up) && /PROTECTED/ ? "" : " not public")
        }
        /^      hiddenapi / && !/SDK/ { print class "." name ":" type " hidden" }'
done | sort -u > "$T/has"
[ -s "$T/has" ] || { echo "check-api: can't read the framework" >&2; exit 1; }
missing=$(comm -23 "$T/uses" "$T/has"; grep -E ' (not public|hidden)$' "$T/has" | grep -F -f <(sed 's/$/ /' "$T/uses") |
    grep -v -x -F -f <(sed 's/$/ hidden/' "${HIDDEN:-/dev/null}") || true)
[ -z "${HIDDEN:-}" ] || missing+=$(sort "$HIDDEN" | comm -13 "$T/uses" - | sed 's/$/ is listed, but not used/')
[ -z "$missing" ] || { echo "check-api: not in the framework or not for apps:" >&2; echo "$missing" >&2; exit 1; }
echo "check-api: $(wc -l < "$T/uses") methods and fields of Android, all there"
