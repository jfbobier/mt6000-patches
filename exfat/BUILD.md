# BUILD.md — build exfat.ko yourself

> This guide builds the baseline 6.0.0 module. For 6.0.0-vdl1, use
> steps 1 and 2 for prerequisites and the router config, then switch to
> [the VDL build instructions](vdl/#build-and-verify).

This is the recommended path. Building against **your own** kernel config
sidesteps the whole risk of loading a module built for a slightly different
system, and it keeps working after firmware updates (rebuild against the new
kernel) in a way a fixed prebuilt binary can't.

The key insight that makes this easy: **you do not need GL.iNet's full firmware
buildroot.** A kernel module is freestanding (it doesn't link against libc), and
GL.iNet's build has `CONFIG_MODVERSIONS` off, so there are no symbol CRCs to
match. All you need is:

1. a vanilla kernel tree at the exact same version (`5.4.238`), and
2. **your device's own kernel config**, pulled from `/proc/config.gz`.

That reduces the job to a standard out-of-tree module build.

> **Historical note:** the older instructions for this device pointed at
> `github.com/gl-inet/gl-infra-builder`. That repository was made private by
> GL.iNet in 2023 and is no longer available. The approach below does not need
> it.

---

## What you need

- An x86-64 Linux PC (Ubuntu/Debian assumed below). A container is fine.
- SSH/SCP access to your router.
- Your router running the target firmware, so you can pull its config.

---

## Step 1 — install the cross toolchain and build deps

```sh
sudo apt update
sudo apt install -y \
  gcc-aarch64-linux-gnu build-essential \
  libssl-dev bc flex bison dwarves \
  git wget xz-utils
```

`gcc-aarch64-linux-gnu` is Ubuntu's stock aarch64 cross-compiler. You do **not**
need GL.iNet's musl toolchain — kernel modules don't use libc.

Verify:

```sh
aarch64-linux-gnu-gcc --version | head -1
```

> **Note on GCC version:** kernel 5.4 predates recent GCC releases by years. If
> `make modules_prepare` later fails inside `scripts/` with errors (not
> warnings), your host GCC is too new for the kernel's host tools. Install an
> older one and pass it as `HOSTCC`:
> ```sh
> sudo apt install -y gcc-12
> make HOSTCC=gcc-12 modules_prepare -j$(nproc)
> ```
> The cross-compiler version is not the issue here — only the host compiler that
> builds the kernel's own tools.

---

## Step 2 — pull your kernel config from the router

This is the part that makes the build match *your* device. Do not substitute a
config from anywhere else.

```sh
mkdir -p ~/kmod-build && cd ~/kmod-build

# from the PC — pull the running kernel's config off the router
scp root@192.168.8.1:/proc/config.gz .
zcat config.gz > running.config

# sanity-check it really came from 5.4.238
head -4 running.config
# should include: # Linux/arm64 5.4.238 Kernel Configuration
```

If your router's IP differs, adjust. If `/proc/config.gz` doesn't exist on your
device, the kernel wasn't built with `CONFIG_IKCONFIG_PROC` — in that case you
cannot use this method reliably and should obtain the exact config another way.

---

## Step 3 — get the matching vanilla kernel and prepare it

```sh
cd ~/kmod-build
wget https://cdn.kernel.org/pub/linux/kernel/v5.x/linux-5.4.238.tar.xz
tar xf linux-5.4.238.tar.xz

cp running.config linux-5.4.238/.config   # keep running.config pristine for diffing

cd linux-5.4.238
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
make olddefconfig
make modules_prepare -j$(nproc)
```

`modules_prepare` generates the headers and build scripts an out-of-tree module
needs (`asm-offsets.h`, `scripts/mod/modpost`, etc.). It's fast — a few minutes,
not a full kernel compile. You do **not** need to build the whole kernel.

### Confirm the config survived `olddefconfig`

`olddefconfig` fills in defaults for options vanilla doesn't recognise (it will
strip out GL.iNet/MediaTek driver options — that's expected and harmless). But
check the options that affect the module ABI and vermagic:

```sh
grep -E '^CONFIG_(SMP|MODULE_UNLOAD|ARM64_4K_PAGES|ARM64_VA_BITS|ARM64_PA_BITS|PGTABLE_LEVELS|DEBUG_INFO|LOCALVERSION)=' .config
grep -E 'CONFIG_PREEMPT' .config
grep -E 'CONFIG_(MODVERSIONS|MODULE_SIG)' .config
```

On the tested 4.8.4 / MT6000 config you should see, among others:

```
CONFIG_SMP=y
CONFIG_PREEMPT_NONE=y            # NOT CONFIG_PREEMPT — this sets the vermagic
CONFIG_ARM64_VA_BITS=39
CONFIG_PGTABLE_LEVELS=3
CONFIG_MODULE_UNLOAD=y
CONFIG_LOCALVERSION=""           # must be empty, or vermagic won't be plain "5.4.238"
# CONFIG_MODVERSIONS is not set
# CONFIG_MODULE_SIG is not set
```

`CONFIG_PREEMPT_NONE=y` and an empty `CONFIG_LOCALVERSION` are what make the
vermagic come out as exactly `5.4.238 SMP mod_unload aarch64`. If either is
different, your module won't match the stock one and won't load.

---

## Step 4 — get the exFAT source and check out the fixed tag

```sh
cd ~/kmod-build
git clone https://github.com/namjaejeon/linux-exfat-oot
cd linux-exfat-oot
git checkout 6.0.0        # commit bed6b02 — contains the overflow fix
```

Tag 6.0.0 already contains the fix (CVE-2022-48665,
[commit `2e9ceb6728f1`](https://nvd.nist.gov/vuln/detail/CVE-2022-48665)), so
**no patching is needed** if you build from this tag.

### Alternative: patch 5.19.1 instead of moving to 6.0.0

If you'd rather stay on the exact source GL.iNet ships (5.19.1) and apply only
the one-line fix, do this instead of the checkout above:

```sh
git checkout 5.19.1
```

Then edit `fatent.c`, in `exfat_zeroed_cluster()`, changing:

```c
	sector_t blknr, last_blknr;
	int i;
```

to:

```c
	sector_t blknr, last_blknr, i;
```

That is the entire fix — one insertion, two deletions. Both approaches produce a
correct module; 6.0.0 also includes a handful of later directory-handling
correctness fixes, while the 5.19.1+patch approach stays byte-for-byte closest
to the vendor build. The baseline binary in [prebuilt/](prebuilt/) is the **6.0.0** build.

---

## Step 5 — build the module

```sh
cd ~/kmod-build/linux-exfat-oot
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export KDIR=$HOME/kmod-build/linux-5.4.238

make KDIR=$KDIR clean
make KDIR=$KDIR
```

A successful build ends with:

```
  LD [M]  .../linux-exfat-oot/exfat.ko
```

> The warning `Module.symvers is missing; modules will have no dependencies and
> modversions` is **expected and harmless** here. `MODVERSIONS` is off on this
> device, and exFAT has no module dependencies (NLS is built into the kernel).

Every command needs `KDIR` set, including `clean` — otherwise the build falls
back to looking for your PC's own kernel headers and fails. If you open a new
shell, re-export the three variables. Consider saving them in a small `env.sh`.

---

## Step 6 — verify before you trust it

Do **not** skip this. See [VERIFY.md](VERIFY.md) for the full procedure. The
short version:

```sh
# vermagic must match your kernel exactly
strings exfat.ko | grep -a vermagic
# expect: vermagic=5.4.238 SMP mod_unload aarch64

# the fix must be present: no sxtw in the zeroing loop, 64-bit counter
aarch64-linux-gnu-objdump -d exfat.ko | \
  sed -n '/<exfat_zeroed_cluster>:/,/^$/p' | grep -c sxtw
# a fixed build has no sxtw inside the loop
```

For full confidence, do the **control build** too: build once from the
unmodified 5.19.1 tag (or 6.0.0 with the fix reverted), and confirm its
disassembly matches your stock module's `exfat_zeroed_cluster` — same struct
offsets, same buggy `sxtw`/32-bit-counter pattern. If the control build
reproduces the stock codegen, your toolchain and config are proven correct, and
the fixed build is trustworthy. This is the strongest check available and is
especially worth it if you can't easily reach the router to recover.

---

## Step 7 — strip debug info (optional but recommended)

The build includes DWARF debug info, making the `.ko` several times larger than
stock. Router flash is limited. Strip it before copying:

```sh
aarch64-linux-gnu-strip --strip-debug exfat.ko
```

Keep an **unstripped** copy on your PC — you'll want it for any future
disassembly/verification.

---

## Reproducibility reference

For cross-checking against this repo's prebuilt binary:

| Item | Value |
|---|---|
| Kernel | linux-5.4.238 (kernel.org) |
| exfat-oot | tag 6.0.0, commit `bed6b023a135dcecd07cfac21ccfa4ef7b3ef7b6` |
| Firmware target | GL.iNet 4.8.4, GL-MT6000 |
| vermagic | `5.4.238 SMP mod_unload aarch64` |
| srcversion | `FB95152C6D726BE4D3D782B` |

Note: exact byte-for-byte reproduction of the sha256 depends on toolchain
version and build paths, so your `srcversion` should match but your sha256 may
differ from the prebuilt if you use a different GCC. `srcversion` (a hash of the
source) matching is the meaningful check that you built the same code.

---

## Save your work for next time

A GL.iNet firmware update will overwrite the installed module. To make the next
rebuild a five-minute job instead of starting over, archive the prepared kernel
tree (the slow part):

```sh
cd ~/kmod-build
tar czf linux-5.4.238-prepared.tar.gz linux-5.4.238/
```

Then head to [INSTALL.md](INSTALL.md).
