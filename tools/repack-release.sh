#!/bin/bash
# Make a flash zip without building Android: take the images of an existing release zip and
# replace what this tree changes in them, i.e. the kernel with its modules, a few files of the
# vendor partition (tools/repack/vendor-files.txt) and, in the system image, SystemUI.apk
# (tools/repack/patch-sysui.py) and the version that tells Android that the system has changed.
#
# The result is not signed: TWRP installs it, LineageOS recovery refuses it. It has a boot image
# for each of the Note II's display panels; the installer (tools/repack/update-binary) picks one.
#
# usage: tools/repack-release.sh <release zip> <payload dir> <out.zip>
#   release zip  lineage-24.0-20261104-UNOFFICIAL-n7100.zip of schlosserleo/n7100-los24
#   payload dir  the binaries that are built outside of this script, flat; they have to match
#                tools/repack/payload.sha1
# environment:
#   BUILD_TOOLS  Android SDK build-tools (aapt2, d8, zipalign, apksigner)
#   TESTKEY      directory with AOSP's testkey and platform key (.pk8 and .x509.pem): the release's
#                overlays and our app are signed with the first, SystemUI with the second (they are
#                public, build/make/target/product/security)
#   PREBUILT     output of tools/build-kernel.sh (default: device/samsung/n7100/prebuilt)
#   STOP=vendor  stop when the vendor image is done and checked: no system or boot images, no zip
#   STOP=system  the same for the system image
# needs: e2fsprogs >= 1.47, kmod, mkbootimg, dtc, llvm-readelf, unzip, zip, python3, a JDK (javac 17
#        or later); 12 GB in TMPDIR
set -Eeuo pipefail
trap 'echo "repack: stopped at line $LINENO" >&2' ERR
export LC_ALL=C PATH=$PATH:/usr/sbin:/sbin
R=$(realpath "$(dirname "$0")/..")
[ $# = 3 ] || { sed -n '2,/^set /{/^set /d;s/^# \?//;p}' "$0"; exit 1; }
SRC=$(realpath "$1")
PAY=$(realpath "$2")
OUT=$(realpath -m "$3")
RP=$R/tools/repack
DT=$R/device/samsung/n7100
P=$(realpath "${PREBUILT:-$DT/prebuilt}")
BASE_SHA256=5599c2cb59adab6cca0af78d44b281df244931fd55f44fd2bb19f276ba2d2fa3
BOOT_MAX=$((8 * 1048576))

die() { echo "repack: $*" >&2; exit 1; }
step() { echo "== $*"; }
T=$(mktemp -d "${TMPDIR:-/var/tmp}/repack.XXXXXX")
trap 'rm -rf "$T"' EXIT

# debugfs goes on after an error and returns 0: whatever it complains about ends the script
dbg() { # [-w] <image> <command file>
    debugfs "${@:1:$#-1}" -f "${!#}" 2> "$T/debugfs.err" || die "debugfs: $(cat "$T/debugfs.err")"
    ! grep -v '^debugfs [0-9]' "$T/debugfs.err" >&2 || die "debugfs complained"
}
image_line() { awk -v n="$1" '$1 == n' "$T/zip/images.txt"; }
check_image() { # <name> <file>
    set -- "$2" $(image_line "$1")
    [ "$(stat -c %s "$1")" = "$3" ] && [ "$(sha1sum < "$1" | cut -d' ' -f1)" = "$4" ] ||
        die "$2 image doesn't match the release's images.txt"
}

step "inputs"
[ "$(sha256sum < "$SRC" | cut -d' ' -f1)" = "$BASE_SHA256" ] || die "$SRC is not the release this script knows"
mkdir "$T/zip" "$T/stage" "$T/label"
unzip -q "$SRC" boot.img system.img.gz vendor.img.gz images.txt -d "$T/zip"
check_image boot "$T/zip/boot.img"
gunzip < "$T/zip/vendor.img.gz" > "$T/vendor.img"
rm "$T/zip/vendor.img.gz"
check_image vendor "$T/vendor.img"
awk '$6 == "payload" { sub(/.*\//, "", $1); print $1 }' "$RP/vendor-files.txt" | sort |
    diff - <(awk '{ print $2 }' "$RP/payload.sha1" | sort) || die "payload.sha1 and vendor-files.txt don't list the same files"
(cd "$PAY" && sha1sum --quiet --strict -c "$RP/payload.sha1") || die "payload: wrong or missing files"
# one build: zImage, modules and Module.symvers as build-kernel.sh left them
(cd "$P" && sha256sum --quiet --strict -c BUILD.sha256) || die "$P is not what build-kernel.sh installed"
[ "$(cd "$P" && find . -type f ! -name BUILD.sha256 | wc -l)" = "$(wc -l < "$P/BUILD.sha256")" ] ||
    die "$P has files build-kernel.sh didn't install"

step "kernel modules"
mkdir "$T/old" "$T/new"
debugfs -R "rdump / $T/old" "$T/vendor.img" > /dev/null 2>&1
M=$T/old/lib/modules
names() { (cd "$1" && ls *.ko); }
diff <(names "$M") <(names "$P/modules") > /dev/null || die "not the release's set of modules"
cmp -s "$P/modules.netfilter" "$T/old/etc/n7100-modules.netfilter" || die "another netfilter list than in the release"
[ "$(for m in "$P"/modules/*.ko; do modinfo -F vermagic "$m"; done | sort -u | wc -l)" = 1 ] ||
    die "modules of more than one kernel"
# every symbol a module imports, with the CRC it was built against, has to be one this kernel
# build exports (the same vermagic doesn't say that: a config option can change the CRCs)
awk '{ print $1, $2 }' "$P/Module.symvers" > "$T/exports"
for m in "$P"/modules/*.ko; do
    modprobe --dump-modversions "$m" | awk -v m="${m##*/}" '{ print $1, $2, m }'
done > "$T/imports"
[ "$(wc -l < "$T/exports")" -gt 1000 ] && [ "$(wc -l < "$T/imports")" -gt 1000 ] || die "no symbol versions"
awk 'NR == FNR { crc[$2] = $1; next } crc[$2] != $1 { print $3 ": " $2; bad = 1 } END { exit bad }' \
    "$T/exports" "$T/imports" >&2 || die "modules don't fit the kernel"
# the release's modules.dep, .alias and .softdep stay, so they have to be right for our modules
meta() { # <dir with .ko> <name>
    mkdir -p "$T/dep/$2/lib/modules/0.0.0"
    cp "$1"/*.ko "$T/dep/$2/lib/modules/0.0.0/"
    depmod -b "$T/dep/$2" 0.0.0 2> /dev/null
    norm "$T/dep/$2/lib/modules/0.0.0" > "$T/dep/$2.txt"
}
norm() {
    sed -E 's#[^ :]*/##g' "$1/modules.dep" |
        awk -F: '{ n = split($2, d, " "); s = $1 ":"; asort(d); for (i = 1; i <= n; i++) s = s " " d[i]; print s }' | sort
    grep -hv '^#' "$1/modules.alias" "$1/modules.softdep" | sort -u
}
meta "$P/modules" ours
norm "$M" > "$T/dep/release.txt"
[ "$(wc -l < "$T/dep/ours.txt")" -gt 1000 ] || die "depmod found nothing"
cmp -s "$T/dep/ours.txt" "$T/dep/release.txt" || die "the release's modules.dep/alias/softdep don't fit our modules"
rm -rf "$T/dep"

step "overlays and apps"
if [ "${STOP:-}" != vendor ]; then
    : "${BUILD_TOOLS:?}" "${TESTKEY:?}"
    gunzip < "$T/zip/system.img.gz" > "$T/system.img"
    check_image system "$T/system.img"
    debugfs -R "dump /system/framework/framework-res.apk $T/framework-res.apk" "$T/system.img" 2> /dev/null
    debugfs -R "dump /system/framework/framework.jar $T/framework.jar" "$T/system.img" 2> /dev/null
    debugfs -R "dump /system/framework/services.jar $T/services.jar" "$T/system.img" 2> /dev/null
    debugfs -R "dump /system/apex/com.android.i18n.apex $T/i18n.apex" "$T/system.img" 2> /dev/null
    unzip -q -o "$T/i18n.apex" apex_payload.img -d "$T"
    debugfs -R "dump /javalib/core-icu4j.jar $T/core-icu4j.jar" "$T/apex_payload.img" 2> /dev/null
    rm "$T/i18n.apex" "$T/apex_payload.img"
    SDK=37
    signer() { "$BUILD_TOOLS/apksigner" verify --print-certs "$1" 2> /dev/null | grep -m1 'SHA-256'; }
    # name, configuration and value of every resource, without the numbers aapt2 gives them
    values() {
        "$BUILD_TOOLS/aapt2" dump resources "$1" | sed -E '/^ *(type|Package|Binary)/d; s/^ *resource 0x[0-9a-f]+ /\n/' |
            awk -v RS= '{ gsub(/\n */, " "); print }' | sort
    }
    link_apk() { # <directory with the manifest and res> [<aapt2 options>...]
        local O=$1; shift
        rm -f "$T/res.zip" "$T/unsigned.apk"
        "$BUILD_TOOLS/aapt2" compile --dir "$O/res" -o "$T/res.zip"
        "$BUILD_TOOLS/aapt2" link -o "$T/unsigned.apk" --manifest "$O/AndroidManifest.xml" -I "$T/framework-res.apk" \
            --min-sdk-version $SDK --target-sdk-version $SDK --version-code $SDK --version-name 17 \
            --preferred-density xhdpi "$@" "$T/res.zip"
    }
    sign_apk() { # <name>
        local signed
        "$BUILD_TOOLS/zipalign" -p 4 "$T/unsigned.apk" "$T/$1.apk"
        "$BUILD_TOOLS/apksigner" sign --key "$TESTKEY/testkey.pk8" --cert "$TESTKEY/testkey.x509.pem" \
            --v4-signing-enabled false "$T/$1.apk" 2> /dev/null
        signed=$(signer "$T/old/overlay/SetupWizardN7100.apk")
        [ -n "$signed" ] && [ "$(signer "$T/$1.apk")" = "$signed" ] ||
            die "$1: not signed with the key of the release"
    }
    # An app without an SDK: stubs/ has the few classes of Android it uses. What they promise is
    # checked against the framework of the release, by name and by type.
    build_app() { # <name> <directory>
        local n=$1 O=$2 J=$T/app
        rm -rf "$J"
        mkdir -p "$J/gen" "$J/stubs" "$J/classes" "$J/dex"
        link_apk "$O" --java "$J/gen"
        javac -nowarn --release 17 -d "$J/stubs" $(find "$O/stubs" -name '*.java')
        javac -nowarn --release 17 -cp "$J/stubs" -d "$J/classes" $(find "$O/src" "$J/gen" -name '*.java')
        "$BUILD_TOOLS/d8" --release --min-api 35 --classpath "$J/stubs" --output "$J/dex" $(find "$J/classes" -name '*.class')
        # hidden.txt: what an app uses that isn't for apps, for its part in the system server
        local jars=("$T"/framework.jar "$T"/core-icu4j.jar) hidden=
        [ ! -e "$O/hidden.txt" ] || { hidden=$O/hidden.txt; jars+=("$T/services.jar"); }
        HIDDEN=$hidden "$RP/check-api.sh" "$BUILD_TOOLS/dexdump" "$J/dex/classes.dex" "${jars[@]}" ||
            die "$n: uses something this Android doesn't have"
        (cd "$J/dex" && zip -q -X "$T/unsigned.apk" classes.dex)
        sign_apk "$n"
    }
    # <overlay> <resource>...: what may differ from the release's overlay, or all that is in an
    # overlay the release doesn't have
    build_overlay() {
        local n=$1 O=$DT/overlay/$1 old=$T/old/overlay/$1.apk; shift
        link_apk "$O"
        sign_apk "$n"
        values "$T/$n.apk" > "$T/$n.new"
        if [ -e "$old" ]; then
            values "$old" > "$T/$n.old"
            [ -s "$T/$n.old" ] || die "$n: can't read the release's overlay"
        else
            : > "$T/$n.old"
        fi
        { diff "$T/$n.old" "$T/$n.new" || true; } | sed -nE 's/^[<>] ([^ ]+).*/\1/p' | sort -u |
            diff <(printf '%s\n' "$@" | sort) - >&2 || die "$n: other differences from the release than the intended ones"
        grep '^>' <(diff "$T/$n.old" "$T/$n.new") || die "$n: nothing changed"
    }
    build_overlay LineageSdkN7100 array/config_deviceKeyHandlerClasses array/config_deviceKeyHandlerLibs \
        integer/config_deviceHardwareKeys integer/config_deviceHardwareWakeKeys \
        integer/config_deviceSupportsButtonBrightnessControl
    build_overlay FrameworksResN7100 bool/config_avoidGfxAccel bool/config_unplugTurnsOnScreen
    build_overlay WifiResN7100 bool/config_wifiSwPnoEnabled
    build_app ChargingN7100 "$DT/charging/app"
    build_app ButtonsN7100 "$DT/buttons"
fi

step "vendor image"
# vendor-files.txt: <path> <replace|new> <mode> <group> <label> <where it comes from>
while read -r path how mode group label from; do
    case "$path" in ''|'#'*) continue ;; esac
    case "$from" in
        payload) f=$PAY/${path##*/} ;;
        release:*) f=$T/old/${from#*:} ;;
        overlay|app) f=$T/${path##*/}; [ "${STOP:-}" = vendor ] && continue ;;
        *) f=$R/$from ;;
    esac
    [ -s "$f" ] || die "$path: $f missing"
    install -D -m 644 "$f" "$T/stage/$path"
    echo "$path $how $mode $group $label"
done < "$RP/vendor-files.txt" > "$T/files"
for m in "$P"/modules/*.ko; do
    install -D -m 644 "$m" "$T/stage/lib/modules/${m##*/}"
    echo "lib/modules/${m##*/} replace 0644 0 vendor_file"
done >> "$T/files"
! grep -lr $'\r' "$T"/stage/bin/*.sh "$T"/stage/etc || die "CRLF line ends"

# directories the release doesn't have, with the label that Android's file_contexts have for them
while read -r path _ _ _ label; do echo "${path%/*} $label"; done < "$T/files" | sort -u | while read -r dir label; do
    [ ! -d "$T/old/$dir" ] || continue
    case "$dir" in app|app/*) echo "$dir vendor_app_file" ;; *) die "$dir: a new directory, with which label?" ;; esac
    [ "$label" = vendor_app_file ] || die "$dir: $label"
done > "$T/dirs"
# app/Name needs app first
awk '{ n = split($1, d, "/"); p = ""; for (i = 1; i <= n; i++) { p = p (i > 1 ? "/" : "") d[i]; if (!(p in s)) { s[p]; print p, $2 } } }' \
    "$T/dirs" | while read -r dir label; do
    [ -d "$T/old/$dir" ] || echo "$dir $label"
done > "$T/newdirs"
while read -r dir label; do
    printf 'u:object_r:%s:s0\0' "$label" > "$T/label/$label"
    echo "mkdir /$dir"
    echo "set_inode_field /$dir mode 040755"
    echo "set_inode_field /$dir uid 0"
    echo "set_inode_field /$dir gid 2000"
    echo "ea_set -f $T/label/$label /$dir security.selinux"
done < "$T/newdirs" > "$T/mkdir.cmd"
[ ! -s "$T/newdirs" ] || dbg -w "$T/vendor.img" "$T/mkdir.cmd" > /dev/null

while read -r path how mode group label; do
    # the attribute has a terminating NUL, which debugfs only writes when it comes from a file
    [ -e "$T/label/$label" ] || printf 'u:object_r:%s:s0\0' "$label" > "$T/label/$label"
    if [ -e "$T/old/$path" ]; then have=replace; else have=new; fi
    [ $have = "$how" ] || die "$path: $have, vendor-files.txt says $how"
    b=${path##*/}
    echo "cd /${path%/*}"
    [ $have = new ] || echo "rm $b"
    echo "write $T/stage/$path $b"
    echo "set_inode_field $b mode 0100${mode#0}"
    echo "set_inode_field $b uid 0"
    echo "set_inode_field $b gid $group"
    echo "ea_set -f $T/label/$label $b security.selinux"
done < "$T/files" > "$T/write.cmd"
dbg -w "$T/vendor.img" "$T/write.cmd" > /dev/null
e2fsck -fn "$T/vendor.img" > "$T/e2fsck.log" 2>&1 || die "e2fsck: $(cat "$T/e2fsck.log")"

# read everything back: our files as intended, all others as they were
debugfs -R "rdump / $T/new" "$T/vendor.img" > /dev/null 2>&1
(cd "$T/stage" && find . -type f | sort) | while read -r f; do
    cmp "$T/stage/$f" "$T/new/$f" || die "$f: not what was written"
done
diff <(cut -d' ' -f1 "$T/files" | sort) \
    <(diff -rqN --no-dereference "$T/old" "$T/new" | sed -E "s#^Files $T/old/(.*) and .* differ\$#\1#; s#^Only in $T/new/?(.*): (.*)\$#\1/\2#" |
        cat - <(while read -r path _; do cmp -s "$T/old/$path" "$T/new/$path" && echo "$path"; done < "$T/files") | sort) ||
    die "other files than the intended ones changed"
paths() { (cd "$1" && find . -mindepth 1 | sed 's#^\./##'); }
diff <({ paths "$T/old"; cut -d' ' -f1 "$T/files" "$T/newdirs"; } | sort -u) <(paths "$T/new" | sort) ||
    die "other files or directories than the intended ones are there"
awk '{ print "stat /" $1; print "ea_get /" $1 " security.selinux" }' "$T/files" "$T/newdirs" > "$T/read.cmd"
dbg "$T/vendor.img" "$T/read.cmd" | awk '
    /^debugfs: stat / { p = substr($3, 2) }
    /Mode: +[0-7]+/ { match($0, /Mode: +[0-7]+/); m = substr($0, RSTART, RLENGTH); sub(/Mode: +/, "", m) }
    /^User:/ { u = $2; g = $4 }
    /^security.selinux/ { l = $0; sub(/.*u:object_r:/, "", l); sub(/:s0\\000"$/, "", l); print p, m, u, g, l }' > "$T/have"
{ awk '{ print $1, $3, 0, $4, $5 }' "$T/files"; awk '{ print $1, "0755", 0, 2000, $2 }' "$T/newdirs"; } | diff - "$T/have" || die "mode, owner or label wrong"

# shared libraries: each one a file of ours needs is in the vendor image, or one that the
# release's own vendor files get from the system
needed() { { llvm-readelf -d "$1" 2> /dev/null || true; } | sed -nE 's/.*NEEDED.*\[(.*)\]/\1/p'; }
find "$T/old" -path "$T/old/lib/modules" -prune -o -type f \( -name '*.so' -o -path '*/bin/*' \) -print |
    while read -r f; do needed "$f"; done | sort -u > "$T/needed.release"
while read -r path _; do
    case "$path" in *.ko|*.sh|*.apk|etc/*) continue ;; esac
    needed "$T/stage/$path" | while read -r l; do
        [ -e "$T/new/lib/$l" ] || [ -e "$T/new/lib/egl/$l" ] || grep -qx "$l" "$T/needed.release" ||
            die "$path needs $l, which isn't there"
    done
done < "$T/files"
echo "$(wc -l < "$T/files") files written, the others unchanged"
[ "${STOP:-}" != vendor ] || { echo "stopped after the vendor image, as asked"; exit 0; }

step "system image"
# SystemUI, signed with the key it had, and without the code compiled from the old one: that no
# longer fits. The phone compiles SystemUI again, but only on the first boot of another system, and
# it knows one by its fingerprints and by ro.build.version.incremental. That gets a suffix which is
# another one whenever SystemUI is, so a release that changes nothing here costs no such boot.
SI=$T/system.img
UI=/system/system_ext/priv-app/SystemUI
VERSION=ro.build.version.incremental
mkdir "$T/sys.old" "$T/sys.new" "$T/sys.files"
debugfs -R "rdump /system $T/sys.old" "$SI" > /dev/null 2>&1
[ "$(find "$T/sys.old" -type f | wc -l)" -gt 1000 ] || die "can't read the system image"
cp "$T/sys.old$UI/SystemUI.apk" "$T/SystemUI.release.apk"
# the row of dots of the PIN, against stubs like the app above
J=$T/sysui
mkdir -p "$J/stubs" "$J/classes" "$J/dex"
javac -nowarn --release 17 -d "$J/stubs" $(find "$RP/sysui/stubs" -name '*.java')
javac -nowarn --release 17 -cp "$J/stubs" -d "$J/classes" $(find "$RP/sysui/src" -name '*.java')
"$BUILD_TOOLS/d8" --release --min-api 28 --classpath "$J/stubs" --output "$J/dex" $(find "$J/classes" -name '*.class')
BASE='Landroid/view/View;' "$RP/check-api.sh" "$BUILD_TOOLS/dexdump" "$J/dex/classes.dex" "$T/framework.jar" ||
    die "SystemUI: our class uses something this Android doesn't have"
"$RP/patch-sysui.py" "$T/SystemUI.release.apk" "$J/dex/classes.dex" "$T/SystemUI.apk"
"$BUILD_TOOLS/apksigner" sign --key "$TESTKEY/platform.pk8" --cert "$TESTKEY/platform.x509.pem" \
    --v1-signing-enabled false --v2-signing-enabled false --v3-signing-enabled true \
    --v4-signing-enabled false --alignment-preserved true "$T/SystemUI.apk" 2> /dev/null
[ -n "$(signer "$T/SystemUI.release.apk")" ] && [ "$(signer "$T/SystemUI.apk")" = "$(signer "$T/SystemUI.release.apk")" ] ||
    die "SystemUI: not signed with the key of the release"
"$BUILD_TOOLS/zipalign" -c -p 4 "$T/SystemUI.apk" > /dev/null || die "SystemUI: not aligned"
install -D "$T/SystemUI.apk" "$T/sys.files$UI/SystemUI.apk"
# every file that has the version: Android reads them one after the other, and the last one wins
suffix=$(sha1sum < "$T/SystemUI.apk" | cut -c1-8)
(cd "$T/sys.old" && grep -rlE --include='*.prop' "^$VERSION=" . | sed 's/^\.//' | sort) > "$T/props"
diff - "$T/props" << END >&2 || die "the version is in other files than the known ones"
/system/build.prop
/system/product/etc/build.prop
END
while read -r f; do
    mkdir -p "$T/sys.files${f%/*}"
    sed -E "s/^(${VERSION//./\\.}=[0-9]+)\$/\1.$suffix/" "$T/sys.old$f" > "$T/sys.files$f"
    [ "$(diff "$T/sys.old$f" "$T/sys.files$f" | grep -c '^>')" = 1 ] || die "$f: no version to change"
done < "$T/props"
{ echo "$UI/SystemUI.apk 0644"; sed 's/$/ 0600/' "$T/props"; } > "$T/sys.changed"
printf 'u:object_r:system_file:s0\0' > "$T/label/system_file"
{
    echo "cd $UI/oat/arm"
    echo "rm SystemUI.odex"
    echo "rm SystemUI.vdex"
    echo "cd $UI/oat"
    echo "rmdir arm"
    echo "cd $UI"
    echo "rmdir oat"
    while read -r f mode; do
        b=${f##*/}
        echo "cd ${f%/*}"
        echo "rm $b"
        echo "write $T/sys.files$f $b"
        echo "set_inode_field $b mode 010$mode"
        echo "set_inode_field $b uid 0"
        echo "set_inode_field $b gid 0"
        echo "ea_set -f $T/label/system_file $b security.selinux"
    done < "$T/sys.changed"
} > "$T/system.cmd"
dbg -w "$SI" "$T/system.cmd" > /dev/null
e2fsck -fn "$SI" > "$T/e2fsck.log" 2>&1 || die "e2fsck: $(cat "$T/e2fsck.log")"
# without what the removed files left in the free blocks: it would only make the zip bigger
e2image -ra "$SI" "$T/system.clean.img" > /dev/null 2>&1
[ "$(stat -c %s "$T/system.clean.img")" = "$(stat -c %s "$SI")" ] || die "e2image: another size"
mv "$T/system.clean.img" "$SI"
e2fsck -fn "$SI" > "$T/e2fsck.log" 2>&1 || die "e2fsck: $(cat "$T/e2fsck.log")"
debugfs -R "rdump /system $T/sys.new" "$SI" > /dev/null 2>&1
diff <(diff -rq --no-dereference "$T/sys.old/system" "$T/sys.new/system" | sed "s#$T/##g" | sort) - << END >&2 || die "other files than the intended ones changed"
Files sys.old/system/build.prop and sys.new/system/build.prop differ
Files sys.old/system/product/etc/build.prop and sys.new/system/product/etc/build.prop differ
Files sys.old$UI/SystemUI.apk and sys.new$UI/SystemUI.apk differ
Only in sys.old$UI: oat
END
while read -r f mode; do
    cmp "$T/sys.files$f" "$T/sys.new$f" || die "$f: not what was written"
    printf 'stat %s\nea_get %s security.selinux\n' "$f" "$f" > "$T/read.cmd"
    [ "$(dbg "$SI" "$T/read.cmd" | grep -cE "Mode: +$mode |^User: +0 +Group: +0 |^security.selinux.*\"u:object_r:system_file:s0.000\"")" -ge 3 ] ||
        die "$f: mode, owner or label wrong"
done < "$T/sys.changed"
[ "$(grep -rhE --include='*.prop' "^$VERSION=" "$T/sys.new" | sort -u | wc -l)" = 1 ] || die "two versions in one system"
rm -rf "$T/sys.old" "$T/sys.new"
grep "^$VERSION=" "$T/sys.files/system/build.prop"
[ "${STOP:-}" != system ] || { echo "stopped after the system image, as asked"; exit 0; }

step "boot images"
unpack_bootimg --boot_img "$T/zip/boot.img" --out "$T/boot" --format mkbootimg -0 > "$T/boot.args"
mapfile -d '' -t ARGS < "$T/boot.args"
mkdir "$T/out"
# both panels are in the device tree appended to the zImage, one of them with status "okay"
enabled_panel() {
    local off; off=$(grep -abPo '\xd0\x0d\xfe\xed' "$1" | tail -1 | cut -d: -f1)
    tail -c +$((off + 1)) "$1" | dtc -q -I dtb -O dts | awk '
        $1 ~ /^panel-.*@/ { p = $1; gsub(/^panel-|@.*/, "", p) }
        p && $1 == "status" { if (/"okay"/) print p; p = "" }'
}
for panel in ea8061 s6evr02; do
    case $panel in ea8061) k=$P/kernel/zImage-dtb ;; *) k=$P/kernel/zImage-dtb-$panel ;; esac
    a=("${ARGS[@]}")
    for i in "${!a[@]}"; do [ "${a[$i]}" != --kernel ] || a[$((i + 1))]=$k; done
    mkbootimg "${a[@]}" -o "$T/out/boot-$panel.img"
    [ "$(stat -c %s "$T/out/boot-$panel.img")" -le $BOOT_MAX ] || die "boot-$panel.img: too big for BOOT"
    unpack_bootimg --boot_img "$T/out/boot-$panel.img" --out "$T/boot-$panel" > /dev/null
    cmp "$k" "$T/boot-$panel/kernel" && cmp "$T/boot/ramdisk" "$T/boot-$panel/ramdisk" || die "boot-$panel.img: wrong contents"
    [ "$(enabled_panel "$T/boot-$panel/kernel")" = "$panel" ] || die "$k: its device tree isn't for the $panel panel"
done
! cmp -s "$T/out/boot-ea8061.img" "$T/out/boot-s6evr02.img" || die "both boot images are the same"

step "zip"
line() { # <name> <file>
    local s; s=$(stat -c %s "$2")
    echo "$1 $s $(sha1sum < "$2" | cut -d' ' -f1) $((s % 1048576 ? 0 : s / 1048576))"
}
{
    line boot-ea8061 "$T/out/boot-ea8061.img"
    line boot-s6evr02 "$T/out/boot-s6evr02.img"
    line system "$T/system.img"
    line vendor "$T/vendor.img"
} > "$T/out/images.txt"
gzip -n -6 < "$T/vendor.img" > "$T/out/vendor.img.gz" &
gzip -n -6 < "$T/system.img" > "$T/out/system.img.gz"
wait $!
rm "$T/zip/system.img.gz"
MEMBERS="boot-ea8061.img boot-s6evr02.img system.img.gz vendor.img.gz"
(cd "$T/out" && sha1sum $MEMBERS | sed 's/  / /') > "$T/out/members.txt"
G=META-INF/com/google/android
mkdir -p "$T/out/$G"
install -m 755 "$RP/update-binary" "$T/out/$G/update-binary"
echo "# dummy, see update-binary" > "$T/out/$G/updater-script"
sh -n "$T/out/$G/update-binary"
rm -f "$OUT"
(cd "$T/out" && zip -q -0 -X "$OUT" $MEMBERS && zip -q -9 -X "$OUT" images.txt members.txt $G/update-binary $G/updater-script)
while read -r sum f; do
    [ "$(unzip -p "$OUT" "$f" | sha1sum | cut -d' ' -f1)" = "$sum" ] || die "$f in the zip is damaged"
done < "$T/out/members.txt"
(cd "$(dirname "$OUT")" && sha256sum "$(basename "$OUT")" | tee "$(basename "$OUT").sha256")
{
    echo "base: $(basename "$SRC") sha256 $BASE_SHA256"
    echo "tree: $(git -C "$R" rev-parse HEAD)$(git -C "$R" diff --quiet HEAD || echo ' with uncommitted changes')"
    cat "$T/out/images.txt"
    (cd "$T/stage" && find . -type f ! -name '*.ko' | sort | xargs sha1sum)
    echo "$(sha1sum < "$T/SystemUI.apk" | cut -d' ' -f1)  $UI/SystemUI.apk"
    grep "^$VERSION=" "$T/sys.files/system/build.prop"
    echo "modules: $(ls "$P/modules" | wc -l), see BUILD.sha256 $(sha256sum < "$P/BUILD.sha256" | cut -d' ' -f1)"
} > "$OUT.contents.txt"
ls -l "$OUT"
