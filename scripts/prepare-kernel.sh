#!/bin/bash
# prepare-kernel.sh — fetch linux-5.4.238, apply YOUR device's config, and
# run modules_prepare so an out-of-tree module can be built against it.
#
# Prerequisite: you must have pulled your router's config to
#   $KMOD_ROOT/running.config
# first. See BUILD.md, "Step 2". This script refuses to guess a config.
#
# Usage:
#   . scripts/env.sh
#   scripts/prepare-kernel.sh
#
# Override KMOD_ROOT / KVER via environment if needed.

set -euo pipefail

KMOD_ROOT="${KMOD_ROOT:-$HOME/kmod-build}"
KVER="${KVER:-5.4.238}"
KMAJ="v5.x"
TARBALL="linux-${KVER}.tar.xz"
URL="https://cdn.kernel.org/pub/linux/kernel/${KMAJ}/${TARBALL}"
CONFIG_SRC="${KMOD_ROOT}/running.config"

cd "$KMOD_ROOT"

if [ ! -f "$CONFIG_SRC" ]; then
	echo "ERROR: $CONFIG_SRC not found."
	echo
	echo "Pull your router's kernel config first (from your PC):"
	echo "  scp root@192.168.8.1:/proc/config.gz $KMOD_ROOT/"
	echo "  zcat $KMOD_ROOT/config.gz > $CONFIG_SRC"
	echo
	echo "Do NOT substitute a config from another device."
	exit 1
fi

# Sanity-check the config really is for this kernel version.
if ! head -4 "$CONFIG_SRC" | grep -q "$KVER"; then
	echo "WARNING: $CONFIG_SRC header does not mention $KVER."
	echo "         First lines are:"
	head -4 "$CONFIG_SRC" | sed 's/^/           /'
	echo "         If this config is from a different kernel, STOP."
	printf "Continue anyway? [y/N] "
	read -r ans
	[ "$ans" = "y" ] || [ "$ans" = "Y" ] || exit 1
fi

if [ ! -f "$TARBALL" ]; then
	echo ">> downloading $URL"
	wget -q --show-progress "$URL"
fi

if [ ! -d "linux-${KVER}" ]; then
	echo ">> extracting $TARBALL"
	tar xf "$TARBALL"
fi

cd "linux-${KVER}"

echo ">> installing device config as .config"
cp "$CONFIG_SRC" .config

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

echo ">> make olddefconfig"
# If your host gcc is too new and this fails inside scripts/, retry with:
#   make HOSTCC=gcc-12 olddefconfig
make olddefconfig

echo ">> checking ABI/vermagic-critical options"
FAIL=0
check() {  # check REGEX  DESCRIPTION
	if ! grep -qE "$1" .config; then
		echo "   MISSING/UNEXPECTED: $2  ($1)"
		FAIL=1
	else
		echo "   ok: $2"
	fi
}
check '^CONFIG_SMP=y'                 'SMP'
check '^CONFIG_PREEMPT_NONE=y'        'PREEMPT_NONE (sets vermagic)'
check '^CONFIG_MODULE_UNLOAD=y'       'MODULE_UNLOAD'
check '^CONFIG_LOCALVERSION=""'       'empty LOCALVERSION'
check '^# CONFIG_MODVERSIONS is not set' 'MODVERSIONS off'
check '^# CONFIG_MODULE_SIG is not set'  'MODULE_SIG off'

if [ "$FAIL" -ne 0 ]; then
	echo
	echo "One or more critical options differ from the tested config."
	echo "Your vermagic may not come out as '5.4.238 SMP mod_unload aarch64',"
	echo "or struct layouts may differ. Review before continuing (see BUILD.md)."
fi

echo ">> make modules_prepare"
# Same HOSTCC note as above if this fails on host-tool compilation.
make modules_prepare -j"$(nproc)"

if [ -f include/generated/asm-offsets.h ] && [ -x scripts/mod/modpost ]; then
	echo
	echo "OK: kernel prepared at $KMOD_ROOT/linux-${KVER}"
	echo "Next: scripts/build-module.sh"
else
	echo "ERROR: modules_prepare did not produce the expected files."
	echo "       See the HOSTCC note in BUILD.md if it failed on host tools."
	exit 1
fi
