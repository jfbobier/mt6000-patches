# Deferred exFAT file growth on the Flint 2

**6.0.0-vdl1** is an optional build for the GL-MT6000 running GL.iNet
4.8.4, ARM64 Linux 5.4.238. It keeps the directory overflow fix from
[6.0.0](../README.md) and changes how the filesystem grows regular files.
The patch is specific to the Linux 5.4 page and buffer-head interfaces.

**Read [Recovery](#recovery) before writing real data.** The old 6.0.0
reader can report a partially initialized file as short or empty. Keep
backups and try the new build on a disposable volume first.

## When this helps

An application may call `ftruncate()` to size a large file before writing
its contents. The original module writes zeros across the extension.
This build reserves the clusters immediately and records two lengths in the
[exFAT stream entry](https://learn.microsoft.com/en-us/windows/win32/fileio/exfat-specification).

* **DataLength** is the logical file size.
* **ValidDataLength (VDL)** counts initialized bytes starting at offset zero.
  The reader supplies zeros for the remaining bytes.

There is only one initialized prefix. A write at 3 GiB in a new 4 GiB file
can still require filling the first 3 GiB. Sequential writes benefit most.
Space usage still reflects the full allocation. Directory clusters are still
zeroed.

The driver handles a boundary inside a sector, clamps VDL on shrink, and
falls back to buffered I/O for direct requests crossing the fully initialized
blocks. Shared mappings that can become writable initialize the tail and use
eager growth while mapped. Large mappings can take time and contended
mapping attempts can return `EAGAIN`.

## Measured writes

A 32 MiB regular file on an ARM64 virtual disk with 512-byte sectors and
128 KiB clusters produced these block-device sector counts. The first two
rows isolate file sizing and payload. The final two include both stages
with the same 32 pieces in a fixed, nonsequential order.

| Test | 6.0.0 | 6.0.0-vdl1 |
|---|---:|---:|
| Grow with ftruncate and flush | 65,540 | 4 |
| Sequential payload after sizing | 65,539 | 65,539 |
| Reordered 1 MiB writes, flush after sizing and at the end | 131,079 | 65,543 |
| Same order, also flush each piece | 131,110 | 122,918 |

The first row saves one 32 MiB pass. In the reordered cases, savings were
about 50% and 6% respectively. Cached zeros can be replaced by payload before
writeback. Exact counts depend on when data reaches the device.

On one Flint 2 with a USB Samsung T9, the deployed binary passed three mounts
of a disposable 32 MiB RAM-backed image and a read-only filesystem check.
An 8 MiB test file retained its length, a partial-sector prefix, zeros in
the gap and data written out of order. An actual download on the T9 still
showed write bursts when the client jumped far ahead. This is a host-write
optimization. These measurements cannot establish NAND wear or a torrent
speedup. Power loss, device failure and long-term operation remain untested.

## Get the driver

The [GitHub prerelease](https://github.com/jfbobier/mt6000-patches/releases/tag/exfat-fw4.8.4-vdl1)
provides [`exfat-6.0.0-vdl1.ko.patched`](https://github.com/jfbobier/mt6000-patches/releases/download/exfat-fw4.8.4-vdl1/exfat-6.0.0-vdl1.ko.patched)
and [SHA256SUMS](SHA256SUMS). Both the release and the local build keep the
`.patched` suffix. **Verify first, then rename manually to `exfat.ko`.**
The suffix is a reminder. It cannot prevent a manual load under the wrong
name. The old [overflow-only prebuilt](../prebuilt/) remains unchanged.

## Build and verify

The [patch](exfat-6.0.0-vdl1.patch) applies to
[linux-exfat-oot 6.0.0 at bed6b02](https://github.com/namjaejeon/linux-exfat-oot/tree/bed6b023a135dcecd07cfac21ccfa4ef7b3ef7b6).
See [credits and provenance](../CREDITS.md) for the upstream VDL changes.
For a manual source review, use `git apply --check` in a clean checkout
of that commit.

From the repository's `exfat/` directory on a Linux build machine, follow
[BUILD.md steps 1 and 2](../BUILD.md) for prerequisites and your router's
own `running.config`. Use a Linux filesystem and a path without whitespace.
The commands below assume ARM64 cross GCC 13, binutils, Git, curl, patch,
xz and the kernel build prerequisites are installed.

```sh
export KMOD_ROOT="$HOME/kmod-build"
curl -fL https://cdn.kernel.org/pub/linux/kernel/v5.x/linux-5.4.238.tar.xz \
    -o "$KMOD_ROOT/linux-5.4.238.tar.xz"
bash scripts/build-vdl.sh
```

Reuse an existing tarball if available. The [build script](../scripts/build-vdl.sh)
verifies the kernel archive and the tested config hash. It exports the pinned
commit from `$KMOD_ROOT/linux-exfat-oot` or clones tag 6.0.0 if absent.
Set `EXFAT_GIT` to an absolute path to reuse another clone. It makes a new
build directory, applies the patch there and leaves the checkout untouched.

The reference build used Ubuntu cross GCC 13.3.0 (13.3.0-6ubuntu2~24.04.2)
and Arch ARM64 binutils 2.47. Set `CC13` to override the cross compiler and
`JOBS` to change parallelism. The script checks the original machine code
and the SHA-256 of the stripped vdl1 release binary. Different toolchains may change the hashes.
Investigate a mismatch before loading. The Linux source tree can warn about
the vendor DMA_SHARED_BUFFER option and an absent Module.symvers after
modules_prepare. The tested config disables CONFIG_MODVERSIONS.

For either a download or a local build, run the following from `exfat/`.
Use an absolute path to the directory holding the candidate and a separate
known working module from your router as described in [VERIFY.md](../VERIFY.md).

```sh
candidate_dir=/path/to/download-or-build
checksums="$PWD/vdl/SHA256SUMS"
(cd "$candidate_dir" && sha256sum -c "$checksums") &&
    bash scripts/verify-module.sh "$candidate_dir/exfat-6.0.0-vdl1.ko.patched" /path/to/stock.ko
```

Only after both checks succeed, rename the candidate in a staging directory
on your PC. This is the manual step. Keep the known working module separate.

```sh
mv -n "$candidate_dir/exfat-6.0.0-vdl1.ko.patched" "$candidate_dir/exfat.ko"
sha256sum "$candidate_dir/exfat.ko"
```

Compare the result with [SHA256SUMS](SHA256SUMS). If `exfat.ko` already
existed, `mv -n` left it in place. Use a fresh staging directory.

Vermagic and offsets in one function can catch mismatches. They cannot
prove full ABI compatibility. Keep the prebuilt binary on the exact target
configuration described above.

## Run the regression tests

With the same kernel archive and source inputs, run the following from
`exfat/`. The guest uses a separate kernel config and does not need
`running.config`, a router or root privileges.

```sh
bash scripts/build-vdl.sh test
```

Install `qemu-system-aarch64`, `exfatprogs`, `python3`, GNU coreutils
and `aarch64-linux-gnu-gcc` with static libc. The tested setup used
QEMU 11.2.0, exfatprogs 1.4.5 and GCC 16.2. Use sparse-file capable storage.
The largest guest image has a logical size of about 2 TB. Copying it to
a filesystem without sparse support can expand it to that size.

The [runner](tests/guest.sh) boots a networkless ARM64 guest eight times,
checks its [test program](tests/init.c) output and runs `fsck.exfat -n`
after each shutdown. Logs stay under the printed build directory.
Cases include 512- and 4096-byte filesystem sectors, truncation and regrowth,
direct reads and writes, shared mappings, concurrent writers, ENOSPC, and a
1200 GiB allocation followed by directory creation. The
[stale-data fixture](tests/poison.py) writes a known nonzero pattern after
byte 713 in a disposable copy. Cold reads and partial writes must hide it.
The test uses only guest disks. The guest modules are incompatible with
the router build.

## Trial and installation

1. Back up the disk and the working kernel module off-device. Keep a wired
   recovery path. Check the device, firmware, config and both verification
   gates. Copy the manually renamed file to `/tmp/exfat.ko` on the router and confirm its
   SHA-256 against the [checksum](SHA256SUMS).
2. Stop storage clients, sync, cleanly unmount **all** exFAT filesystems and
   disconnect valuable disks. Check `/proc/mounts` and the module's reference
   count. Never force an unload. The older install helper targets plain 6.0.0.
3. During maintenance, if exfat is loaded and unused, run `rmmod exfat`.
   Load the candidate with `insmod /tmp/exfat.ko lazy_extend=1`. Check the
   values below. If loading fails, keep production disks disconnected and
   investigate the kernel log.
4. Test a disposable volume using your usual mount options, including a
   grow, partial write, unmount, remount and byte comparison. Check it
   unmounted with `fsck.exfat -n`. Keep it separate from older readers.
5. After successful tests, verify the on-disk module path. On the supported
   build, stage the verified binary alongside `/lib/modules/5.4.238/exfat.ko`,
   compare the copy, then rename it over that file and sync. Keep the
   backup outside the module search path. The default is `lazy_extend=1`.
   Confirm the loaded version after every reboot or firmware update before
   allowing access to production disks. Firmware updates can replace the
   module. A temporary RAM-only swap also disappears after a reboot.

```sh
cat /sys/module/exfat/version                 # 6.0.0-vdl1
cat /sys/module/exfat/srcversion              # E6798FFBDE7EF517CA05703
cat /sys/module/exfat/parameters/lazy_extend  # Y
```

## Recovery

**A binary rollback can change the visible size of existing files.**
The [6.0.0 lookup code](https://github.com/namjaejeon/linux-exfat-oot/blob/bed6b023a135dcecd07cfac21ccfa4ef7b3ef7b6/namei.c)
uses ValidDataLength for file size. For example, a 2 MiB file with 713
initialized bytes can appear to be only 713 bytes long. Avoid writing
such files with an old driver. A clean fsck result does not establish that
the two lengths are equal.

To stop deferred growth, keep the VDL-aware reader. With storage clients
stopped, all exFAT filesystems unmounted and the installed vdl1 binary
verified, reload it with the flag off during maintenance.

```sh
rmmod exfat && insmod /lib/modules/5.4.238/exfat.ko lazy_extend=0
cat /sys/module/exfat/parameters/lazy_extend  # N
```

This setting lasts until the next module load. It leaves existing partial
files intact. Before downgrading to an older reader, fully initialize any
remaining tails with a VDL-aware driver and verify that both lengths match
for every file. If that cannot be established, keep using a compatible
reader or restore a verified backup onto a separate volume that the old
driver can read safely.
