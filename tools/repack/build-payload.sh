#!/bin/bash
# Build the three small binaries of tools/repack-release.sh's payload that aren't part of the
# Android build yet: the voice PCM holder for calls, the program that waits for the charger to
# pause, and the shim in front of Mesa's EGL. With the NDK and the tinyalsa commit below the result
# is the same to the byte as the released one.
#
# The others are from the device tree, built outside of an Android tree as well: the radio HAL and
# libril (device/samsung/n7100/ril, API 35, aidl of build-tools 36), the vibrator HAL
# (device/samsung/n7100/vibrator), and the NDK's libc++_shared.so, stripped. In a full build
# (tools/build-android.sh) Android.bp builds the two HALs. The USB HAL is LineageOS', see
# build-usb-hal.sh.
#
# The radio settings of Semco's Wi-Fi modules (brcmfmac4334-sdio.samsung,n7100-semco*.txt) come out of
# tools/extract-blobs.sh.
#
# usage: tools/repack/build-payload.sh <ndk> <tinyalsa> <payload dir>
#   ndk       Android NDK r28c
#   tinyalsa  a checkout of https://github.com/tinyalsa/tinyalsa at a7cd26a
set -Eeuo pipefail
R=$(realpath "$(dirname "$0")/../..")
[ $# = 3 ] || { sed -n '2,/^set /{/^set /d;s/^# \?//;p}' "$0"; exit 1; }
BIN=$(realpath "$1")/toolchains/llvm/prebuilt/linux-x86_64/bin
TA=$(realpath "$2")
mkdir -p "$3"
OUT=$(realpath "$3")
CC=$BIN/armv7a-linux-androideabi35-clang
DT=$R/device/samsung/n7100
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"

cp "$DT/callaudio/n7100-voice.c" .
"$CC" -O2 -Wall -Wno-unused-parameter -I"$TA/include" -o n7100-voice n7100-voice.c "$TA"/src/*.c -ldl

cp "$DT/charging/n7100-charging.c" .
"$CC" -O2 -Wall -Wextra -o n7100-charging n7100-charging.c

cp "$DT/eglshim/shim.c" "$DT/eglshim/forward.txt" .
sed 's/.*/SLOT(&)/' forward.txt > slots.inc
{
    printf '\t.syntax unified\n\t.arch armv7-a\n\t.arm\n\t.text\n'
    # jump to the real function; all registers but ip and the stack stay as they are
    while read -r n; do
        cat <<EOT
	.globl	$n
	.type	$n, %function
	.p2align 2
$n:
	ldr	ip, 1f
0:	add	ip, pc, ip
	ldr	pc, [ip]
1:	.word	slot_$n - (0b + 8)
	.size	$n, . - $n
EOT
    done < forward.txt
} > fwd.S
"$CC" -O2 -fPIC -Wall -Wextra -c shim.c -o shim.o
"$CC" -c fwd.S -o fwd.o
"$CC" -shared -Wl,-soname,libEGL_mesa_n7100shim.so -Wl,--no-undefined -Wl,-z,now \
    -o libEGL_mesa.so shim.o fwd.o -llog -ldl

"$BIN/llvm-strip" --strip-unneeded n7100-voice n7100-charging libEGL_mesa.so
install -m 755 n7100-voice n7100-charging libEGL_mesa.so "$OUT/"
cd "$OUT" && grep -E ' (n7100-voice|n7100-charging|libEGL_mesa\.so)$' "$R/tools/repack/payload.sha1" | sha1sum -c
