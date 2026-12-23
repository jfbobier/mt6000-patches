#!/bin/bash
# verify-module.sh — check a candidate exfat.ko before you trust it.
#
# Runs the two gates from VERIFY.md:
#   Gate 1: vermagic matches the target kernel
#   Gate 2: struct-field offsets match your STOCK module (catches wrong-config)
# plus a check that the overflow fix is actually present.
#
# Usage:
#   scripts/verify-module.sh CANDIDATE.ko [STOCK.ko]
#
# CANDIDATE.ko : the module you want to load (built or downloaded).
# STOCK.ko     : your current, working module, for the offset comparison.
#                Get it with, on the router:
#                  find /lib/modules -name exfat.ko -exec cp {} /root/exfat-stock.ko \;
#                then scp it to your PC. Optional but STRONGLY recommended.
#
# Needs aarch64-linux-gnu-objdump and binutils' strings.

set -uo pipefail

EXPECT_VERMAGIC="5.4.238 SMP mod_unload aarch64"
OBJDUMP="${CROSS_COMPILE:-aarch64-linux-gnu-}objdump"

CAND="${1:-}"
STOCK="${2:-}"

if [ -z "$CAND" ] || [ ! -f "$CAND" ]; then
	echo "usage: $0 CANDIDATE.ko [STOCK.ko]"
	exit 2
fi

if [ -n "$STOCK" ] && [ ! -f "$STOCK" ]; then
    echo "Working reference module not found: $STOCK" >&2
    exit 2
fi
work=$(mktemp -d) || exit 1
trap 'rm -f "$work"/{stock,cand}.{asm,off}; rmdir "$work"' EXIT

extract_offsets() {
    local mod=$1 out=$2
    "$OBJDUMP" -d "$mod" | sed -n '/<exfat_zeroed_cluster>:/,/^$/p' > "$out.asm" &&
        grep -oE '#(0x)?[0-9a-fA-F]+\]' "$out.asm" | sort -u > "$out.off" &&
        test -s "$out.off"
}

fail=0

echo "=== Gate 1: vermagic ==="
VM=$(strings "$CAND" | sed -n 's/^vermagic=//p' | head -1)
echo "candidate vermagic: $VM"
echo "expected          : $EXPECT_VERMAGIC"
if [ "$VM" = "$EXPECT_VERMAGIC" ]; then
	echo "-> OK"
else
	echo "-> MISMATCH. Do not load on a 5.4.238 router. If your kernel differs,"
	echo "   build your own (BUILD.md). This is a fail-safe, not a bug."
	fail=1
fi
echo

echo "=== Fix presence: exfat_zeroed_cluster ==="
if ! extract_offsets "$CAND" "$work/cand"; then
    echo "Cannot inspect exfat_zeroed_cluster in candidate. Stop." >&2
    exit 1
fi
NSXTW=$(grep -c sxtw "$work/cand.asm")
echo "sxtw count in exfat_zeroed_cluster: $NSXTW"
if [ "$NSXTW" -ne 0 ]; then
    echo "Unexpected sign extension. Inspect the counter before loading."
    fail=1
fi

if [ -n "$STOCK" ]; then
    echo "=== Gate 2: struct offsets vs stock ==="
    if ! extract_offsets "$STOCK" "$work/stock"; then
        echo "Cannot inspect exfat_zeroed_cluster in reference. Stop." >&2
        exit 1
    fi
    if ! grep -Eq '#(920|0x398)\]' "$work/stock.off"; then
        echo "Missing expected s_fs_info offset 920 in reference."
        fail=1
    fi
	echo "-- full offset-set diff (empty = matching offsets)"
	if diff -u "$work/stock.off" "$work/cand.off"; then
		echo "   ok: offset sets identical"
	else
		echo "   MISMATCH: struct offsets differ. Kernel config likely differs."
		echo "   Do NOT load. Build your own (BUILD.md)."
		fail=1
	fi
	echo
else
	echo "=== Gate 2: SKIPPED (no stock module provided) ==="
	echo "Strongly recommended: re-run with your stock module as the 2nd argument."
	echo "This is the check that catches a matching-version-but-wrong-config module."
	echo
fi

echo "=== srcversion ==="
grep -ao 'srcversion=[0-9A-F]*' "$CAND" || echo "(none — genuine for GL.iNet stock, present for rebuilt)"
echo

if [ "$fail" -ne 0 ]; then
    echo "RESULT: one or more checks FAILED. Do not load this module."
    exit 1
fi
if [ -z "$STOCK" ]; then
    echo "RESULT: incomplete. Repeat with a working reference module before loading."
elif strings "$CAND" | grep '^version=6\.0\.0-vdl' >/dev/null; then
    echo "RESULT: screening checks passed. Verify vdl/SHA256SUMS before manual rename."
    echo "Use vdl/README.md for the VDL-specific installation and recovery steps."
else
    echo "RESULT: screening checks passed. See INSTALL.md before loading."
fi
