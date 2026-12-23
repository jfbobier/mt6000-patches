# INSTALL.md — load, roll back, and make it persist

> **These instructions cover plain 6.0.0.** For 6.0.0-vdl1 use
> [the VDL trial and installation guide](vdl/#trial-and-installation).
> If a disk has been used with deferred growth, follow [VDL recovery](vdl/#recovery)
> before booting or mounting with an older driver. Partially initialized
> files may appear truncated with an older reader.

Before doing anything here, you should have already run the checks in
[VERIFY.md](VERIFY.md). Do not load a module that hasn't passed them.

Save a backup, load the candidate in memory and test on a disposable volume
before making it permanent. The boot loader for modules can load exFAT
before the first mount. A reboot after a RAM-only test restores the previous
module on disk. It cannot undo filesystem changes.

Router IP is assumed to be `192.168.8.1` and the mount point `/mnt/sda1` —
adjust to your setup. Run router commands over SSH as root.

---

## Step 1 — copy the module to the router and save a rollback

```sh
# from your PC
scp exfat.ko root@192.168.8.1:/root/exfat-fixed.ko
```

```sh
# on the router — save your CURRENT working module first
find /lib/modules -name 'exfat.ko' -exec cp {} /root/exfat-stock.ko \;
ls -l /root/exfat-stock.ko /root/exfat-fixed.ko
```

`/root/exfat-stock.ko` is your rollback. Keep it. Also keep a copy on your PC.

> Your stock module has a vermagic but **no `srcversion`** field (GL.iNet's build
> doesn't emit one). So `grep srcversion` on the stock file returning nothing is
> normal, not a sign of a bad copy. Your rebuilt/prebuilt module *does* have a
> srcversion, which is how you tell them apart once loaded.

---

## Step 2 — load in memory only (does not touch /lib/modules)

Make sure nothing is using the volume first — a forced unmount can itself cause
corruption.

```sh
# stop anything using the disk (samba, transmission, etc.) then:
fuser -m /mnt/sda1          # shows any processes holding the mount
sync
umount /mnt/sda1
rmmod exfat
insmod /root/exfat-fixed.ko

# confirm what's loaded
lsmod | grep exfat
cat /sys/module/exfat/srcversion
dmesg | tail -20
```

`cat /sys/module/exfat/srcversion` should print your module's srcversion (for
the prebuilt, `FB95152C6D726BE4D3D782B`). An empty result means the stock module
is what's loaded — something went wrong with the swap.

Remount with the **same options your system normally uses** — don't use bare
defaults, or file ownership/permissions may change under your file-sharing
service. On GL.iNet's NAS setup these are typically:

```sh
mount -t exfat -o rw,noatime,nodiratime,uid=65534,gid=65534,fmask=0000,dmask=0000,allow_utime=177777,iocharset=utf8 /dev/sda1 /mnt/sda1
```

(Check your current options first with `mount | grep sda1` *before* unmounting,
and reuse exactly those.)

The file in `/lib/modules/` is still the previously installed module.

---

## Step 3 — test before making it permanent

Exercise the disk, ideally with writes that land past the ~1.1 TB mark (that's
where the bug lived). Then check integrity:

```sh
# write some data into a directory that will grow into high clusters
mkdir -p /mnt/sda1/zerotest
for i in $(seq 1 500); do
  dd if=/dev/urandom of=/mnt/sda1/zerotest/f$i bs=1M count=4 2>/dev/null
done

sync
umount /mnt/sda1
fsck.exfat -n -v /dev/sda1     # exfatprogs; -n = read-only check
```

A clean `fsck.exfat -n` after heavy writes past the boundary is the success
criterion. `exfatprogs` (which provides `fsck.exfat`) ships on recent GL.iNet
firmware; if it's missing, `opkg update && opkg install exfatprogs`.

Run `fsck` on an **unmounted** volume for an authoritative result — a mounted
filesystem may hold dirty state not yet on disk.

If checks fail, stop writes, preserve logs and keep the disk unmounted
while investigating. Check the installed driver before reconnecting it.

---

## Step 4 — make it permanent

Only after the module has proven itself:

```sh
cp /root/exfat-fixed.ko /lib/modules/5.4.238/exfat.ko
sync
depmod -a
sync
md5sum /lib/modules/5.4.238/exfat.ko /root/exfat-fixed.ko   # must match
```

The two `sync` calls matter: `/lib/modules` is on an overlay, and `sync` forces
the write through to flash instead of leaving it in cache where an unexpected
reboot would lose it.

**No reboot is required** — the copy is the change, and the fixed module is
already running from Step 2. Rebooting only to "confirm" spends risk for
information you'll get anyway on the next restart. If you do reboot, confirm with
`cat /sys/module/exfat/srcversion`.

---

## Rollback

**Stop here if the volume may contain partial VDL files.** See
[recovery with a compatible reader](vdl/#recovery) first. The commands
below only replace the module on disk.

Two levels, both one-liners. Keep all three module files in `/root`
(they're tiny — well under 350 KB combined).

```sh
# back to your fixed module (if you replaced it with something else)
cp /root/exfat-fixed.ko /lib/modules/5.4.238/exfat.ko && sync && depmod -a && sync

# back to GL.iNet stock (the original, buggy module — last resort)
cp /root/exfat-stock.ko /lib/modules/5.4.238/exfat.ko && sync && depmod -a && sync
```

Then either reboot, or `umount → rmmod exfat → insmod <the module>`.

**Identifying what's loaded** at any time:

```
srcversion E6798FFBDE7EF517CA05703  -> optional 6.0.0-vdl1
srcversion FB95152C6D726BE4D3D782B  -> the prebuilt 6.0.0 fixed module
srcversion <your own value>          -> a module you built yourself
srcversion empty                     -> GL.iNet stock (buggy)
```

```sh
cat /sys/module/exfat/srcversion
```

---

## Stop opkg and firmware updates from silently reverting you

### opkg

opkg still thinks the stock `kmod-fs-exfat` package owns
`/lib/modules/5.4.238/exfat.ko` — it doesn't checksum the file, so it won't
notice you replaced the contents. An `opkg upgrade` or reinstall would overwrite
your fix with the buggy stock module. Pin the package:

```sh
opkg flag hold kmod-fs-exfat
opkg status kmod-fs-exfat        # should show: install hold installed
```

(On GL.iNet you likely never run `opkg upgrade` anyway — vendor firmware pins
package versions — but the hold flag is cheap insurance.)

### Firmware updates — the real hazard

A GL.iNet firmware update rewrites the whole rootfs. That reverts
`/lib/modules/5.4.238/exfat.ko` to stock **and** wipes `/root` unless preserved.

Preserve the module *sources* (not the installed file) across sysupgrade:

```sh
echo '/root/exfat-fixed.ko' >> /etc/sysupgrade.conf
echo '/root/exfat-stock.ko' >> /etc/sysupgrade.conf
```

Do **not** add `/lib/modules/...` to that list — carrying a module blindly
across a possible kernel change is how you end up with a volume that won't mount.
Keep copies on your PC regardless; GL.iNet's updater doesn't always honour
`sysupgrade.conf` the way vanilla OpenWrt does, and it only applies when "keep
settings" is selected.

### After ANY firmware update

```sh
uname -r
cat /sys/module/exfat/srcversion
```

1. **Check the kernel version first.** If `uname -r` is still `5.4.238`, your
   module is still valid — copy it back (Step 4) and you're done.
2. **If the kernel version changed at all** (even a point release), the vermagic
   no longer matches and you **must rebuild** against the new kernel. Pull the
   new `/proc/config.gz`, get the matching kernel source, and repeat
   [BUILD.md](BUILD.md). This is what the prepared-kernel tarball you saved is
   for.
3. An empty srcversion tells you stock came back and you're running the buggy
   module again.

The failure mode of a version mismatch is benign: `insmod` refuses and the drive
doesn't mount. Annoying, not destructive.

---

## A note on unattended reboots

On the tested setup, GL.iNet's file-sharing service mounts the exFAT volume at
boot, which means your **permanent** module (Step 4) loads automatically after a
reboot — good. But it also means that if you've *only* loaded in memory (Step 2)
and not yet made it permanent, a reboot drops you back to stock silently. Until
Step 4 is done, check `lsmod`/`srcversion` after any reboot before trusting the
volume with heavy writes.
