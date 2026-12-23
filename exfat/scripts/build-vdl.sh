#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run without root. Each invocation uses a new directory on a Linux filesystem.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
vdl="$here/../vdl"
case "${1:-build}" in
    build|test) mode=${1:-build} ;;
    *) echo "Usage: bash build-vdl.sh [build|test]" >&2; exit 2 ;;
esac
root=$(realpath "${KMOD_ROOT:-$HOME/kmod-build}")
cd "$root"
if [[ $root =~ [[:space:]] ]]; then
    echo "Use a build directory without whitespace for Linux 5.4 kbuild." >&2
    exit 1
fi

# Use a pristine source tree for out-of-tree builds, even if the normal
# overflow build already configured an in-tree kernel under KMOD_ROOT.
echo '70a2b2da85598eba6a73cdc0749e441cbdf3011d9babcb7028a46aa8d98aa91f  linux-5.4.238.tar.xz' | sha256sum -c -
if [[ $mode == build ]]; then
    echo '2953054a4fb22eb0f7755df9f26501470ee5aa7c5142c866c3b6c229224cd002  running.config' | sha256sum -c -
fi
work=$(mktemp -d "$root/vdl-$mode.XXXXXXXX")
echo "Build directory: $work"
cd "$work"
commit=bed6b023a135dcecd07cfac21ccfa4ef7b3ef7b6
src=${EXFAT_GIT:-$root/linux-exfat-oot}
if [[ ! -d $src ]]; then
    src="$work/upstream"
    git clone -q --depth=1 -b 6.0.0 https://github.com/namjaejeon/linux-exfat-oot.git "$src"
fi
mkdir base13 port13
git -C "$src" archive "$commit" -- '*.c' '*.h' Makefile | tar xf - -C base13
cp base13/* port13/
patch -d port13 --batch --forward --fuzz=0 -p1 < "$vdl/exfat-6.0.0-vdl1.patch"

tar xf "$root/linux-5.4.238.tar.xz"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
export KS="$PWD/linux-5.4.238"
export KBUILD_BUILD_VERSION=1 KBUILD_BUILD_USER=lab KBUILD_BUILD_HOST=arch
export KBUILD_BUILD_TIMESTAMP='Wed Mar 22 12:00:00 UTC 2023'
kmake() {
    local out=$1
    shift
    make -j"${JOBS:-4}" -s -C "$KS" O="$PWD/$out" \
        HOSTCFLAGS="-O2 -std=gnu11 -fcommon -Wno-error" "$@"
}

if [[ $mode == test ]]; then
    # The guest builds against its own kernel configuration.
    source "$vdl/tests/guest.sh"
    exit 0
fi

cc=${CC13:-aarch64-linux-gnu-gcc-13}
mkdir kr13
cp "$root/running.config" kr13/.config
kmake kr13 CC="$cc" olddefconfig
kmake kr13 CC="$cc" modules_prepare
for d in base13 port13; do
    kmake kr13 CC="$cc" KCFLAGS="-ffile-prefix-map=$PWD/$d=/usr/src/exfat/$d" \
        M="$PWD/$d" CONFIG_EXFAT_FS=m modules
    aarch64-linux-gnu-objcopy -O binary -j .text "$d/exfat.ko" "$d/kernel-text"
done
echo '972cd5812602ef96dc659592815e05847cd5a1ce24a1ce55f45b073ba8279ccd  base13/kernel-text' | sha256sum -c -
out="$work/exfat-6.0.0-vdl1.ko.patched"
aarch64-linux-gnu-strip --strip-debug -R .note.gnu.build-id -o "$out" port13/exfat.ko
sha256sum -c "$vdl/SHA256SUMS"
echo "Exact match with the release checksum. See vdl/README.md before renaming the file."
