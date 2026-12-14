#!/bin/sh
# env.sh — source this before building: `. scripts/env.sh`
#
# Sets the three variables every out-of-tree module build command needs.
# Re-source it in every new shell (they don't persist across shells).
#
# Override KMOD_ROOT if your working tree isn't ~/kmod-build.

: "${KMOD_ROOT:=$HOME/kmod-build}"

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export KDIR="$KMOD_ROOT/linux-5.4.238"

echo "ARCH=$ARCH"
echo "CROSS_COMPILE=$CROSS_COMPILE"
echo "KDIR=$KDIR"

if [ ! -d "$KDIR" ]; then
	echo "WARNING: $KDIR does not exist yet."
	echo "         Run scripts/prepare-kernel.sh first (see BUILD.md)."
fi

if ! command -v ${CROSS_COMPILE}gcc >/dev/null 2>&1; then
	echo "WARNING: ${CROSS_COMPILE}gcc not found."
	echo "         Install it: sudo apt install gcc-aarch64-linux-gnu"
fi
