# scripts/

Helpers for building, verifying, and loading the module. They automate the
steps in [BUILD.md](../BUILD.md), [VERIFY.md](../VERIFY.md), and
[INSTALL.md](../INSTALL.md) — read those for the full explanation of what each
step does and why. The scripts are convenience, not a substitute for
understanding the process.

Run on your **PC** unless noted otherwise.

| Script | Where | What it does |
|---|---|---|
| `env.sh` | PC | `source` it to set `ARCH`, `CROSS_COMPILE`, `KDIR`. Re-source in each new shell. |
| `prepare-kernel.sh` | PC | Downloads linux-5.4.238, applies **your** `running.config`, runs `modules_prepare`. Refuses to run without your device config. |
| `build-module.sh` | PC | Clones linux-exfat-oot, checks out the tag (default `6.0.0`), builds, and runs self-checks. |
| `verify-module.sh` | PC | Vermagic + struct-offset + fix-presence checks. Pass your stock module as 2nd arg for the full ABI comparison. |
| `install-module.sh` | **router** | Saves a rollback, vermagic-gates, and loads the module **in memory only**. Never makes it permanent. |

For [6.0.0-vdl1](../vdl/) use `bash scripts/build-vdl.sh` from
`exfat/` or add `test` for the ARM64 regression suite. Follow the
[VDL guide](../vdl/#trial-and-installation) for the manual rename and
installation. The existing install helper is for the baseline build.

## Typical flow for 6.0.0

On the PC:

```sh
# one-time: pull your router's config (see BUILD.md Step 2)
mkdir -p ~/kmod-build
scp root@192.168.8.1:/proc/config.gz ~/kmod-build/
zcat ~/kmod-build/config.gz > ~/kmod-build/running.config

. scripts/env.sh
scripts/prepare-kernel.sh
scripts/build-module.sh                 # -> ~/kmod-build/exfat-6.0.0.stripped.ko

# get your stock module for the offset check
scp root@192.168.8.1:/lib/modules/5.4.238/exfat.ko ./stock.ko   # (may need to find it first)
scripts/verify-module.sh ~/kmod-build/exfat-6.0.0.stripped.ko ./stock.ko
```

On the router:

```sh
scp ~/kmod-build/exfat-6.0.0.stripped.ko root@192.168.8.1:/root/exfat-fixed.ko
# then, on the router:
sh install-module.sh /root/exfat-fixed.ko /mnt/sda1
# test (INSTALL.md Step 3), then make permanent yourself if happy
```

## If you downloaded the prebuilt module instead of building

Rename is deliberate — do it consciously after verifying:

```sh
scripts/verify-module.sh exfat-6.0.0.ko stock.ko     # verify FIRST
mv exfat-6.0.0.ko exfat.ko                            # then rename
```

## Notes

- The scripts assume router IP `192.168.8.1` and mount point `/mnt/sda1` in
  examples only; pass your own where relevant.
- `install-module.sh` is intentionally the one script that will **not** touch
  `/lib/modules/`. Making the change permanent is a manual step, on purpose, so
  you only do it after testing.
- If `prepare-kernel.sh` fails inside `scripts/` during host-tool compilation,
  your host GCC is too new for kernel 5.4 — see the `HOSTCC=gcc-12` note in
  [BUILD.md](../BUILD.md).
