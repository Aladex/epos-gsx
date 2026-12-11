#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the patched snd-usb-audio module for a given kernel release.
# Used by DKMS (MAKE[0]) and by scripts/build-module.sh.
#   dkms-build.sh <kernel-release> <work-dir> <patch-file>
#   dkms-build.sh --fetch-all    only cache the sources for every installed 7.x
#                                kernel (used by 69-epos-gsx1000-fetch.hook)
# The kernel.org tarball matching the kernel version is downloaded once and cached.
set -euo pipefail

# 7.3.6-1-arch -> 7.3.6; a zero patch level (7.4.0) maps to the 7.4 tarball
kernel_version() {
    local v
    v=$(echo "$1" | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
    echo "${v%.0}"
}

# fetch_sources <kernel-version>: make $CACHE/linux-<version>/sound/usb exist
fetch_sources() {
    local kver=$1 tarball="$CACHE/linux-$1.tar.xz" path host
    [ -d "$CACHE/linux-$kver/sound/usb" ] && return 0
    if [ ! -f "$tarball" ]; then
        path="pub/linux/kernel/v${kver%%.*}.x/linux-$kver.tar.xz"
        for host in cdn.kernel.org mirrors.edge.kernel.org; do
            if curl -sSfL --connect-timeout 15 --retry 4 --retry-delay 5 \
                    --retry-all-errors -o "$tarball.part" "https://$host/$path"; then
                mv "$tarball.part" "$tarball"
                break
            fi
            echo "dkms-build.sh: download from $host failed" >&2
        done
        if [ ! -f "$tarball" ]; then
            rm -f "$tarball.part"
            echo "dkms-build.sh: could not download linux-$kver sources" >&2
            return 1
        fi
    fi
    tar -C "$CACHE" -xf "$tarball" "linux-$kver/sound/usb" || return 1
    # Only the sound/usb subtree is needed; drop the large tarball afterwards
    rm -f "$tarball"
}

if [ "${1:-}" = "--fetch-all" ]; then
    CACHE=${EPOS_GSX_CACHE:-/var/cache/epos-gsx1000}
    mkdir -p "$CACHE"
    rc=0
    for dir in "${EPOS_GSX_MODULES:-/usr/lib/modules}"/7.*/build/include; do
        [ -d "$dir" ] || continue
        krel=$(basename "${dir%/build/include}")
        fetch_sources "$(kernel_version "$krel")" || rc=1
    done
    exit $rc
fi

KREL=$1
WORK=$(cd "$2" && pwd)
PATCH=$(realpath "$3")
KBUILD=/lib/modules/$KREL/build
KVER=$(kernel_version "$KREL")

if [ "$(id -u)" = 0 ]; then
    CACHE=${EPOS_GSX_CACHE:-/var/cache/epos-gsx1000}
else
    CACHE=${EPOS_GSX_CACHE:-$WORK/cache}
fi
mkdir -p "$CACHE"

if ! fetch_sources "$KVER"; then
    echo "dkms-build.sh: rerun with network access:" \
         "dkms install epos-gsx1000/<version> -k $KREL" >&2
    exit 1
fi
src="$CACHE/linux-$KVER/sound/usb"

rm -rf "$WORK/usb"
cp -r "$src" "$WORK/usb"
patch -d "$WORK/usb" -p3 < "$PATCH"

llvm=()
grep -q '^CONFIG_CC_IS_CLANG=y' "$KBUILD/.config" && llvm=(LLVM=1)
make -C "$KBUILD" M="$WORK/usb" "${llvm[@]}" -j"$(nproc)" modules
