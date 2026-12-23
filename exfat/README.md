# exFAT drivers for GL.iNet Flint 2 (GL-MT6000)

> Part of [mt6000-patches](../README.md). Unofficial, at your own risk: read the
> warning in the top-level README before applying anything here.

## Choose a build

Both builds target GL.iNet 4.8.4 with ARM64 Linux 5.4.238 and fix the
large-volume directory overflow ([CVE-2022-48665](https://nvd.nist.gov/vuln/detail/CVE-2022-48665)).

| Build | When to choose it | Instructions |
|---|---|---|
| **6.0.0** | The original overflow fix with upstream file growth behavior | [Build](BUILD.md), [verify](VERIFY.md), [install](INSTALL.md) |
| **[6.0.0-vdl1](vdl/)** | Optional backport for applications that size files before writing them | [Source, tests and install](vdl/), [GitHub prerelease](https://github.com/jfbobier/mt6000-patches/releases/tag/exfat-fw4.8.4-vdl1) |

**Before downgrading** read the [VDL recovery notes](vdl/#recovery).
A partially initialized file may appear short or empty with 6.0.0. The
vdl1 release requires a manual rename from `.ko.patched` after verification.

The remaining sections cover the original overflow fix. Deferred growth
can also help smaller volumes.

---

## Is this you?

All of the following need to be true for this module to be both relevant and
loadable:

- **Device:** GL.iNet GL-MT6000 (Flint 2)
- **Firmware:** GL.iNet 4.8.4 (`cat /etc/glversion`)
- **Kernel:** `5.4.238` (`uname -r`) — this must match **exactly**
- **Filesystem:** a large exFAT volume (the bug needs a partition big enough to
  hold ~1.1 TB+ of data)
- **Driver:** the out-of-tree `kmod-fs-exfat` package (GL.iNet ships
  namjaejeon/linux-exfat-oot, not the in-kernel exFAT driver)

If your kernel is anything other than `5.4.238`, **the prebuilt module will not
load** (see [Scope](#scope-and-honest-limitations)). That's a safety feature,
not a defect.

---

## The bug, in one paragraph

exFAT allocates space in clusters. When the driver hands out a fresh cluster
for a **directory**, it must zero that cluster first — otherwise whatever data
previously occupied those sectors gets interpreted as directory entries. The
function that does the zeroing, `exfat_zeroed_cluster()`, used a signed 32-bit
`int` as its sector loop counter. On a 512-byte-sector disk, sector numbers
cross the signed-32-bit boundary (2^31 sectors) at about 1.0995 TB. Past that
point the counter goes negative, the zeroing loop's unsigned comparison fails
immediately, and **the loop never runs**. The new directory cluster keeps its
stale contents. exFAT then reads that garbage as directory entries: entry types
scattered across 0x80–0xFF, checksum-mismatch errors, cross-linked clusters.

The upstream description puts it plainly: *"Using int type for sector index,
there will be overflow in a large capacity partition. For example, if storage
with sector size of 512 bytes and partition capacity is larger than 2TB, there
will be overflow."*

Introduced upstream in kernel 5.19
(commit `1b6138385499`, "exfat: reduce block requests when zeroing a cluster")
and fixed in 6.0 (commit `2e9ceb6728f1`). GL.iNet's 4.8.4 firmware ships
linux-exfat-oot **5.19.1**, which carries the regression; this repo ships a
build from tag **6.0.0**, which does not.

### Symptoms you might see

- `fsck.exfat` reporting damage in several directories, most or all located
  physically past the ~1.1 TB mark on the disk
- Files that were written correctly reading back with wrong contents
  (e.g. torrent re-checks failing, archive extraction errors)
- Directory listings with garbage names or I/O errors
- `dmesg` messages about dentry checksum failures

Note: the clean, in-tree Linux fix and this rebuild are *preventive*. They stop
**new** corruption. They do not repair damage already written to disk — for that
you need `fsck.exfat` (without `-n`) and you should expect to lose whatever was
already cross-linked. Back up anything important first.

---

## Two ways to use this

**Building it yourself is the recommended path.** It sidesteps the entire class
of problems that come from loading a stranger's kernel module, and the process
is documented step by step.

- **[BUILD.md](BUILD.md)** — reproducible compile from source. Start here.
- **[VERIFY.md](VERIFY.md)** — the checks you must run before loading *any*
  module, whether you built it or downloaded it. **Not optional.**
- **[INSTALL.md](INSTALL.md)** — loading, rollback, making it persist, and
  surviving firmware updates.

If you choose to use the [prebuilt module](prebuilt/), treat it as the
acknowledged-risk fallback and read the warning below first.

---

## ⚠ Read this before loading a prebuilt module

A kernel module runs in **ring 0** — full privilege, direct access to kernel
memory and your data. There is no sandbox. This module's whole job is to manage
a filesystem that holds your files.

**What can go wrong, and how bad it is:**

- **Wrong kernel version → module refuses to load.** Harmless. `insmod` rejects
  it because the "vermagic" string doesn't match. You get an error and nothing
  happens.
- **Right kernel version but a different kernel *config* → the module can load
  and then corrupt data.** This is the dangerous case, and a matching vermagic
  string alone does **not** rule it out. If a device has the same kernel version
  but different struct layouts, the module reads kernel structures at the wrong
  offsets. On a NAS that means silent data loss — the exact thing you came here
  to fix. [VERIFY.md](VERIFY.md) exists to catch this; run it.
- **Reboot and data risks.** A bad module can panic the kernel. The
  firmware can autoload exFAT on boot. A reboot can restore an older
  binary after a RAM-only test, but it cannot undo writes to the volume.
  Test with a disposable disk first and keep production disks disconnected.

**Before you load anything:** save a copy of your current, working `exfat.ko`
so you have a known-good rollback. [INSTALL.md](INSTALL.md) shows how.

This software is provided **as-is, with no warranty of any kind**. You are
responsible for your own data. Back up anything you can't afford to lose before
you start.

---

## Scope and honest limitations

**Original 6.0.0 test results.** See [vdl/](vdl/) for the separate VDL tests.

| Item | Value |
|---|---|
| Device | GL.iNet GL-MT6000 (Flint 2) |
| Firmware | GL.iNet 4.8.4 |
| Kernel | 5.4.238, aarch64 (Cortex-A53) |
| exfat-oot source | tag 6.0.0 (commit `bed6b02`) |
| Result | ran ~1 week under load with the disk filled past 90%; clean `fsck.exfat -n` |

**Other GL.iNet firmware versions:** likely fine *if and only if* the kernel is
also `5.4.238` and built with a compatible config — but this is a hypothesis,
not a tested claim. The vermagic gate means the prebuilt module simply won't
load on a different kernel version, which fails safe. Matching kernel version is
**necessary but not sufficient**; the config must match too, which is what
[VERIFY.md](VERIFY.md) checks. GL.iNet has pinned the MT6000 to kernel 5.4
(their proprietary MediaTek WiFi blob requires it), so the kernel is unlikely to
move within the 4.x firmware line — but confirm with `uname -r` after any update.

**Devices other than the MT6000:** the bug affects any exfat-oot build derived
from 5.19.x sources on a >2TB-capable exFAT volume. But other devices almost
certainly have a different kernel config, so **do not** load this prebuilt
module on them. Build your own following [BUILD.md](BUILD.md) and verify it.

**Kernel and driver versions differ on this device.** The 5.19 regression
can affect earlier kernels that load a backported 5.19.x exFAT module.
Check which driver your router actually uses.

**This is a 2022 snapshot, not a current security baseline.** Tag 6.0.0 was
chosen specifically for the overflow fix. Newer exFAT bugs have been found and
fixed upstream since (e.g. CVE-2025-38692, CVE-2025-40307), and those fixes are
**not** in this build. This repo solves one specific corruption bug on one
specific device. Don't treat the module as fully patched against everything.

---

## Credits and license

The exFAT driver is **[linux-exfat-oot](https://github.com/namjaejeon/linux-exfat-oot)**
by Namjae Jeon and contributors. The overflow fix
([commit `2e9ceb6728f1`](https://nvd.nist.gov/vuln/detail/CVE-2022-48665)) is by
Yuezhang Mo. All credit for the actual driver and the fix belongs upstream.

The original module uses unmodified upstream tag 6.0.0. The optional
[VDL patch](vdl/exfat-6.0.0-vdl1.patch) adapts later upstream work to
5.4.238. See [CREDITS.md](CREDITS.md) for both builds.

Because the compiled module is a derivative work of the GPLv2-licensed driver,
everything here is distributed under the **GNU General Public License v2.0**.
See [LICENSE](../LICENSE) and [CREDITS.md](CREDITS.md).
