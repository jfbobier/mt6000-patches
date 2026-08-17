#!/bin/bash
# build-module.sh — build exfat.ko from linux-exfat-oot against the kernel
# prepared by prepare-kernel.sh, then run the self-checks.
#
# Usage:
#   . scripts/env.sh
#   scripts/build-module.sh              # builds tag 6.0.0 (default)
#   TAG=5.19.1 PATCH=1 scripts/build-module.sh   # builds 5.19.1 + the one-line fix
#
# On success, leaves the built module at:
#   $KMOD_ROOT/exfat-<TAG>.ko            (unstripped)
#   $KMOD_ROOT/exfat-<TAG>.stripped.ko   (debug-stripped, for the router)

set -euo pipefail

KMOD_ROOT="${KMOD_ROOT:-$HOME/kmod-build}"
KDIR="${KDIR:-$KMOD_ROOT/linux-5.4.238}"
TAG="${TAG:-6.0.0}"
PATCH="${PATCH:-0}"          # set to 1 to apply the one-line fix (needed only for <6.0.0)
REPO="https://github.com/namjaejeon/linux-exfat-oot"
SRC="$KMOD_ROOT/linux-exfat-oot"

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
STRIP="${CROSS_COMPILE}strip"
OBJDUMP="${CROSS_COMPILE}objdump"

if [ ! -x "$KDIR/scripts/mod/modpost" ]; then
	echo "ERROR: kernel not prepared at $KDIR"
	echo "       Run scripts/prepare-kernel.sh first."
	exit 1
fi

if [ ! -d "$SRC" ]; then
	echo ">> cloning $REPO"
	git clone "$REPO" "$SRC"
fi

cd "$SRC"
echo ">> checking out $TAG"
git fetch --tags --quiet
git checkout --quiet "$TAG"
git reset --hard --quiet "$TAG"   # discard any prior patch

if [ "$PATCH" = "1" ]; then
	echo ">> applying one-line overflow fix to fatent.c"
	# int i;  ->  fold i into the sector_t declaration
	perl -0pi -e \
	  's/\tsector_t blknr, last_blknr;\n\tint i;\n/\tsector_t blknr, last_blknr, i;\n/' \
	  fatent.c
	if ! git diff --quiet fatent.c; then
		echo "   patch applied:"
		git --no-pager diff --stat fatent.c
	else
		echo "   ERROR: patch did not match. fatent.c may already be fixed,"
		echo "          or the declaration differs in this tag. Inspect manually."
		exit 1
	fi
fi

echo ">> building"
make KDIR="$KDIR" clean >/dev/null 2>&1 || true
make KDIR="$KDIR"

if [ ! -f exfat.ko ]; then
	echo "ERROR: build did not produce exfat.ko"
	exit 1
fi

OUT="$KMOD_ROOT/exfat-${TAG}${PATCH:+.p$PATCH}.ko"
cp exfat.ko "$OUT"
echo ">> built: $OUT"

echo
echo "=== self-checks ==="

echo "-- vermagic (must be: 5.4.238 SMP mod_unload aarch64)"
strings "$OUT" | grep -a vermagic || echo "   (none found?!)"

echo "-- srcversion"
grep -ao 'srcversion=[0-9A-F]*' "$OUT" || echo "   (none)"

echo "-- overflow fix present? (0 = fixed, no sxtw in the zeroing loop)"
NSXTW=$("$OBJDUMP" -d "$OUT" | sed -n '/<exfat_zeroed_cluster>:/,/^$/p' | grep -c sxtw || true)
echo "   sxtw count in exfat_zeroed_cluster: $NSXTW"
if [ "$NSXTW" -eq 0 ]; then
	echo "   -> looks FIXED (64-bit loop counter)"
else
	echo "   -> WARNING: sxtw present; this build may still have the bug"
fi

echo "-- sha256"
sha256sum "$OUT"

# stripped copy for the router
"$STRIP" --strip-debug "$OUT" -o "${OUT%.ko}.stripped.ko"
echo
echo ">> stripped copy for the router: ${OUT%.ko}.stripped.ko"
echo "   sha256:"
sha256sum "${OUT%.ko}.stripped.ko"

echo
echo "Next: verify against your stock module (see VERIFY.md, Gate 2),"
echo "then follow INSTALL.md. Rename to exfat.ko when installing."
