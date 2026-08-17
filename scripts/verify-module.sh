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
NSXTW=$("$OBJDUMP" -d "$CAND" 2>/dev/null | sed -n '/<exfat_zeroed_cluster>:/,/^$/p' | grep -c sxtw)
echo "sxtw count in loop: $NSXTW  (0 = fixed, 64-bit counter)"
if [ "$NSXTW" -ne 0 ]; then
	echo "-> WARNING: sxtw present; candidate may still have the overflow bug."
fi
echo

if [ -n "$STOCK" ] && [ -f "$STOCK" ]; then
	echo "=== Gate 2: struct offsets vs stock ==="
	fn=exfat_zeroed_cluster
	"$OBJDUMP" -d "$STOCK" | sed -n "/<$fn>:/,/^$/p" \
		| grep -oE '#(0x)?[0-9a-fx]+\]' | sort -u > /tmp/stock.off
	"$OBJDUMP" -d "$CAND"  | sed -n "/<$fn>:/,/^$/p" \
		| grep -oE '#(0x)?[0-9a-fx]+\]' | sort -u > /tmp/cand.off

	# the key field: s_fs_info, seen as [x??, #920] on the tested build
	echo "-- checking key offset #920 (super_block->s_fs_info)"
	if "$OBJDUMP" -d "$STOCK" | sed -n "/<$fn>:/,/^$/p" | grep -q '#920\]'; then
		if "$OBJDUMP" -d "$CAND" | sed -n "/<$fn>:/,/^$/p" | grep -q '#920\]'; then
			echo "   ok: both reference offset #920"
		else
			echo "   MISMATCH: stock uses #920 but candidate does not"
			fail=1
		fi
	else
		echo "   note: stock does not show #920 here; comparing full offset sets instead"
	fi

	echo "-- full offset-set diff (empty = identical layout)"
	if diff -u /tmp/stock.off /tmp/cand.off; then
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

if [ "$fail" -eq 0 ]; then
	echo "RESULT: checks passed. Proceed per INSTALL.md (rename to exfat.ko on install)."
else
	echo "RESULT: one or more checks FAILED. Do not load this module."
	exit 1
fi
