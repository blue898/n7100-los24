#!/bin/bash
# Build LineageOS' basic USB HAL for tools/repack-release.sh's payload, outside of an Android tree.
# It reports one port that is always a device, which is what a phone without USB-C needs: without a
# port, Settings greys out the choice between file transfer, tethering and so on. The release has
# AOSP's example HAL, which only knows the ports of /sys/class/typec. It takes that one's place and
# name in the vendor image, so that its init and VINTF files fit. In a full build
# (tools/build-android.sh) device.mk has LineageOS' package instead.
#
# usage: tools/repack/build-usb-hal.sh <ndk> <aidl> <frameworks/native> <libbinder_ndk.so> <hardware/interfaces>
#                                      <hardware/lineage/interfaces> <payload dir>
#   ndk                          Android NDK r28c
#   aidl                         of build-tools 36
#   frameworks/native            android-16.0.0_r4, for the headers in libs/binder/ndk
#   libbinder_ndk.so             of the phone: the NDK's has no functions for services
#   hardware/interfaces          LineageOS/android_hardware_interfaces, a0221f1 (usb/aidl)
#   hardware/lineage/interfaces  LineageOS/android_hardware_lineage_interfaces, a8cf59b (usb/aidl-basic)
set -Eeuo pipefail
[ $# = 7 ] || { sed -n '2,/^set /{/^set /d;s/^# \?//;p}' "$0"; exit 1; }
R=$(realpath "$(dirname "$0")/../..")
BIN=$(realpath "$1")/toolchains/llvm/prebuilt/linux-x86_64/bin
AIDL=$(realpath "$2")
NATIVE=$(realpath "$3")/libs/binder/ndk
BINDER=$(realpath "$4")
API=$(realpath "$5")/usb/aidl/aidl_api/android.hardware.usb/4
HAL=$(realpath "$6")/usb/aidl-basic
mkdir -p "$7"
OUT=$(realpath "$7")
NAME=android.hardware.usb-service.example
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"

mkdir -p gen/include gen/src shim/android-base src
(cd "$API" && find android -name '*.aidl' | sort) > aidl.txt
while read -r f; do
    "$AIDL" --lang=ndk --structured --stability=vintf --version 4 --hash "$(head -1 "$API/.hash")" \
        --min_sdk_version=35 -I "$API" -h gen/include -o gen/src "$API/$f"
done < aidl.txt

# stand-ins for the little of libbase it uses
cat > shim/android-base/logging.h << 'EOF'
#pragma once
#include <android/log.h>
#include <cstdlib>
#include <sstream>
#ifndef LOG_TAG
#define LOG_TAG "android.hardware.usb-service.basic"
#endif
struct N7100Log {
    int prio;
    std::ostringstream s;
    ~N7100Log() {
        __android_log_write(prio, LOG_TAG, s.str().c_str());
        if (prio == ANDROID_LOG_FATAL) abort();
    }
};
#define LOG(sev) N7100Log{ANDROID_LOG_##sev, {}}.s
#define CHECK(c) if (c) {} else N7100Log{ANDROID_LOG_FATAL, {}}.s << "Check failed: " #c " "
EOF
cat > shim/android-base/file.h << 'EOF'
#pragma once
#include <fcntl.h>
#include <unistd.h>
#include <string>
namespace android::base {
inline bool WriteStringToFile(const std::string& content, const std::string& path) {
    int fd = open(path.c_str(), O_WRONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return false;
    bool ok = TEMP_FAILURE_RETRY(write(fd, content.data(), content.size())) == (ssize_t)content.size();
    return close(fd) == 0 && ok;
}
}  // namespace android::base
EOF
cp "$HAL"/{Usb.cpp,Usb.h,service.cpp} src/
# this kernel has no switch for USB data: what asks for that gets an error, as from any other HAL
# that can't do it
find gen/src src -name '*.cpp' | sort | xargs -P "$(nproc)" -I{} sh -c '
    "$0" -std=c++20 -Os -fPIE -fvisibility=hidden -ffunction-sections -ffile-prefix-map="$1"=binder -Wall -Werror -Wno-unused-parameter \
        -DUSB_CONTROL_PATH="\"/proc/sys/kernel/deny_new_usb\"" \
        -DUSB_CONTROL_ENABLE="\"1\"" -DUSB_CONTROL_DISABLE="\"0\"" \
        -Ishim -Isrc -Igen/include -idirafter "$1/include_cpp" -idirafter "$1/include_platform" -DBINDER_STABILITY_SUPPORT \
        -c "$2" -o "$(echo "$2" | tr / _).o"' \
    "$BIN/armv7a-linux-androideabi35-clang++" "$NATIVE" {}
"$BIN/armv7a-linux-androideabi35-clang++" -pie -Wl,--gc-sections -Wl,-z,now -Wl,--no-undefined \
    -o "$NAME" $(ls *.o | sort) "$BINDER" -llog
"$BIN/llvm-strip" --strip-unneeded "$NAME"
install -m 755 "$NAME" "$OUT/"
cd "$OUT" && grep " $NAME\$" "$R/tools/repack/payload.sha1" | sha1sum -c
