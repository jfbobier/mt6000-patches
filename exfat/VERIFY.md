# VERIFY.md — run these checks before loading any exfat.ko

**This applies whether you built the module or downloaded it.** Do not skip it,
and do not load a module that fails any check. The whole point of these steps is
to catch the dangerous failure mode — a module that loads but reads kernel
structures at the wrong offsets, which corrupts data silently.

Two gates: the **vermagic** check (necessary, easy, catches wrong kernel
version) and the **struct-offset** check (catches the wrong-config case that
vermagic can't). Run both.

---

## Optional 6.0.0-vdl1 release

Check the [vdl1 checksum](vdl/SHA256SUMS) before manually renaming the
`.ko.patched` file. Its srcversion is `E6798FFBDE7EF517CA05703`.
Both builds use the same vermagic and require the checks below. For vdl1
use the [VDL installation and recovery guide](vdl/#trial-and-installation).

## Reference values for the original 6.0.0 module

If you're using the prebuilt binary from [`prebuilt/`](prebuilt/), these are the
expected identity values. Confirm them before anything else.

| Property | Expected value |
|---|---|
| vermagic | `5.4.238 SMP mod_unload aarch64` |
| srcversion | `FB95152C6D726BE4D3D782B` |
| sha256 | `edcf4b4a3dbc95f2c4fb4e02e95f97cf5b0cd72b1d2eb10e655a46b77aa28660` |
| built from | linux-exfat-oot tag 6.0.0, commit `bed6b02` |

```sh
sha256sum prebuilt/exfat-6.0.0.ko
# must print: edcf4b4a3dbc95f2c4fb4e02e95f97cf5b0cd72b1d2eb10e655a46b77aa28660
```

A mismatch here means the download is corrupt or altered — stop and re-fetch.

---

## Gate 1 — vermagic (necessary)

The kernel refuses to load a module whose vermagic doesn't match the running
kernel exactly. Check it before you try, so you get a clear answer instead of a
cryptic `insmod` error.

```sh
# your running kernel
uname -r
# must be: 5.4.238

# the module's vermagic
strings exfat.ko | grep -a vermagic
# must be: vermagic=5.4.238 SMP mod_unload aarch64
```

The vermagic string encodes kernel version, SMP, preemption model, and
architecture. All four must match your kernel. If `uname -r` is not `5.4.238`,
**stop** — the prebuilt module is not for your kernel. Build your own from
[BUILD.md](BUILD.md).

If the strings differ in the preemption field (e.g. yours says `preempt`), the
module was built against a differently-configured kernel and must not be forced.

---

## Gate 2 — struct offsets (catches what vermagic can't)

Vermagic tells you the kernel *version* matches. It does **not** tell you the
kernel *config* matches. Two kernels with the same version but different
`.config` can lay out core structures like `struct super_block` differently. A
module built against one will misread the other's structures — and that
corrupts data without any error.

The check: compare where the module reads key struct fields against where your
**stock** (currently-installed, known-working) module reads them. If they agree,
the layouts match and the module is safe to load. This works even though the
functions themselves may differ between versions, because you're comparing the
*field offsets*, which come from the kernel headers, not from the driver code.

### Step 1: get your stock module

```sh
# on the router — find and copy your currently-installed module
find /lib/modules -name 'exfat.ko' -exec cp {} /root/exfat-stock.ko \;
```

Copy both `/root/exfat-stock.ko` and the module you want to verify to a PC with
`binutils` for aarch64 (`aarch64-linux-gnu-objdump`). On the router itself,
BusyBox `objdump` may not be available or complete, so a PC is easier.

### Step 2: disassemble `exfat_zeroed_cluster` in both

```sh
aarch64-linux-gnu-objdump -d exfat-stock.ko | \
  sed -n '/<exfat_zeroed_cluster>:/,/^$/p' > stock.asm

aarch64-linux-gnu-objdump -d exfat.ko | \
  sed -n '/<exfat_zeroed_cluster>:/,/^$/p' > candidate.asm
```

### Step 3: compare the struct-field offsets

Near the top of the function you'll see a chain of loads that walk from the
inode to the exFAT superblock info. On the tested build these are:

```
ldr  x20, [x0,  #40]      inode->i_sb
ldr  x19, [x20, #920]     super_block->s_fs_info     <-- the key one
ldp  w22, w2, [x19, #20]  fields inside exfat_sb_info
ldr  x0,  [x20, #192]     super_block->s_bdev
ldr  w2,  [x20, #24]      super_block->s_blocksize
ldrb w1,  [x20, #20]      super_block->s_blocksize_bits
```

The **`#920` offset for `s_fs_info`** is the one that matters most. It sits deep
inside `struct super_block`, so if it matches, every field ahead of it is laid
out identically — which means the kernel headers agree and the module is
ABI-compatible with your kernel.

```sh
# pull just the offset constants from each and compare
grep -oE '#(0x)?[0-9a-fx]+\]' stock.asm | sort -u > stock.off
grep -oE '#(0x)?[0-9a-fx]+\]' candidate.asm | sort -u > candidate.off
diff stock.off candidate.off
```

Matching offsets in one function rule out some layout errors. Other
struct fields and exported symbols still need to match. Treat this as
a screening check and test on a disposable filesystem.

**If any struct offset differs: stop.** Your kernel's config differs from the
one the module was built against. Loading it risks silent corruption. Build your
own from [BUILD.md](BUILD.md) instead.

(The *instructions* may differ harmlessly — a different compiler schedules code
differently and allocates registers differently. What must match are the
**offset constants** in the loads, because those come from struct layout, not
code generation.)

---

## Confirming the fix is actually present

Separately from safety, you can confirm the module contains the overflow fix.
In a **fixed** build, the sector loop in `exfat_zeroed_cluster` uses 64-bit
registers throughout, with **no `sxtw`** (sign-extend-word) instruction in the
loop:

```sh
# BUGGY build shows a 32-bit counter and sign extension:
#   mov  w21, w23        (i = (int)blknr, truncated to 32 bits)
#   sxtw x1, w21         (sign-extend before compare)
#   add  w21, w21, #0x1  (32-bit increment)
#
# FIXED build uses 64-bit throughout, no sxtw:
#   mov  x20, x23
#   add  x20, x20, #0x1
#   cmp  x22, x20

grep -c sxtw candidate.asm
```

If you see `sxtw` inside the loop body, the module still has the bug. The
prebuilt module here has the fix (verified: no `sxtw` in the loop, 64-bit
counter).

---

## Summary checklist

Before loading, confirm all of:

- [ ] `uname -r` is exactly `5.4.238`
- [ ] module vermagic is exactly `5.4.238 SMP mod_unload aarch64`
- [ ] (prebuilt only) sha256 matches the reference value
- [ ] `s_fs_info` offset (`#920`) matches between stock and candidate
- [ ] no other struct offsets differ between stock and candidate
- [ ] you have saved a rollback copy of your stock module

Only then proceed to [INSTALL.md](INSTALL.md).
