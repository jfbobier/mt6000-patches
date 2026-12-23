#!/bin/sh
# install-module.sh — RUN THIS ON THE ROUTER.
#
# Safely swaps in a candidate exfat.ko IN MEMORY ONLY (does not touch
# /lib/modules), after saving a rollback copy of your current module.
# A reboot always returns you to stock until you make it permanent yourself.
#
# Usage (on the router):
#   sh install-module.sh /root/exfat-fixed.ko [/mnt/sda1]
#
# It will NOT make the change permanent. See INSTALL.md, "Step 4" for that,
# once you've tested.

MOD="${1:-}"
MNT="${2:-/mnt/sda1}"
EXPECT_VERMAGIC="5.4.238 SMP mod_unload aarch64"

if [ -z "$MOD" ] || [ ! -f "$MOD" ]; then
	echo "usage: sh install-module.sh /path/to/exfat.ko [mountpoint]"
	exit 2
fi

# The VDL release has its own trial and recovery procedure.
case "$MOD" in
    *.patched)
        echo "Refusing .patched file. Verify it and rename manually per vdl/README.md."
        exit 2
        ;;
esac
if grep -q '^6\.0\.0-vdl' /sys/module/exfat/version 2>/dev/null ||
   strings "$MOD" | grep -q '^version=6\.0\.0-vdl'; then
    echo "VDL detected. Use vdl/README.md for installation and recovery."
    exit 2
fi

# 1. vermagic gate
VM=$(strings "$MOD" 2>/dev/null | sed -n 's/^vermagic=//p' | head -1)
if [ "$VM" != "$EXPECT_VERMAGIC" ]; then
	echo "REFUSING: vermagic mismatch."
	echo "  module : $VM"
	echo "  kernel : $(uname -r) (expected vermagic: $EXPECT_VERMAGIC)"
	exit 1
fi
echo "vermagic ok: $VM"

# 2. save rollback if not already saved
if [ ! -f /root/exfat-stock.ko ]; then
	SRC=$(find /lib/modules -name 'exfat.ko' 2>/dev/null | head -1)
	if [ -n "$SRC" ]; then
		cp "$SRC" /root/exfat-stock.ko
		echo "saved rollback: /root/exfat-stock.ko (from $SRC)"
	else
		echo "WARNING: could not find an installed exfat.ko to back up."
	fi
else
	echo "rollback already present: /root/exfat-stock.ko"
fi

# 3. capture current mount options so we can restore them
OPTS=$(mount | sed -n "s#.* on $MNT type exfat (\(.*\))#\1#p")
if [ -n "$OPTS" ]; then
	echo "current mount options: $OPTS"
fi

# 4. check nothing is holding the mount
if mount | grep -q " on $MNT "; then
	echo "processes using $MNT:"
	fuser -m "$MNT" 2>/dev/null || echo "  (none reported)"
	printf "unmount %s and swap the module now? [y/N] " "$MNT"
	read -r ans
	[ "$ans" = "y" ] || [ "$ans" = "Y" ] || { echo "aborted."; exit 1; }
	sync
	umount "$MNT" || { echo "umount failed — stop your file-sharing/torrent services first."; exit 1; }
fi

# 5. swap in memory
rmmod exfat 2>/dev/null
if ! insmod "$MOD"; then
	echo "insmod FAILED. dmesg tail:"
	dmesg | tail -10
	echo "attempting to restore stock..."
	insmod /root/exfat-stock.ko 2>/dev/null && echo "stock reloaded."
	exit 1
fi

echo "loaded. srcversion now:"
cat /sys/module/exfat/srcversion 2>/dev/null || echo "(none)"

# 6. remount with the same options as before (or a sane default)
if [ -n "$OPTS" ]; then
	mount -t exfat -o "$OPTS" "$(mount | sed -n 's#\(/dev/[a-z0-9]*\) on '"$MNT"'.*#\1#p' 2>/dev/null || echo /dev/sda1)" "$MNT" 2>/dev/null
fi
if ! mount | grep -q " on $MNT "; then
	echo
	echo "NOTE: not remounted automatically. Mount manually with your usual options, e.g.:"
	echo "  mount -t exfat -o rw,noatime,nodiratime,uid=65534,gid=65534,fmask=0000,dmask=0000,allow_utime=177777,iocharset=utf8 /dev/sda1 $MNT"
fi

echo
echo "Loaded IN MEMORY ONLY. /lib/modules is untouched; a reboot reverts to stock."
echo "Test it (see INSTALL.md Step 3). To make permanent AFTER testing:"
echo "  cp $MOD /lib/modules/\$(uname -r)/exfat.ko && sync && depmod -a && sync"
