# Credits and provenance

## The driver

The exFAT driver in this repository is
**[linux-exfat-oot](https://github.com/namjaejeon/linux-exfat-oot)**, the
out-of-tree build of the Linux exFAT filesystem, maintained by
**Namjae Jeon** and contributors. All credit for the driver belongs to its
upstream authors. The original 6.0.0 build uses unmodified upstream sources.

## The fix

The specific bug fixed here is
**[CVE-2022-48665](https://nvd.nist.gov/vuln/detail/CVE-2022-48665)** —
*"exfat: fix overflow for large capacity partition."*

- **Author of the fix:** Yuezhang Mo
- **Reviewed by:** Andy Wu, Aoyama Wataru; **Acked by:** Sungjong Seo
- **Upstream mainline commit:** `2e9ceb6728f1` (merged for Linux 6.0)
- **Regression introduced by:** commit `1b6138385499`
  ("exfat: reduce block requests when zeroing a cluster"), first present in
  Linux 5.19
- **In linux-exfat-oot:** included as of tag **6.0.0** (commit
  `03aa12a`, "exfat: fix overflow for large capacity partition")

The fix is a one-line change in `fatent.c`: the sector loop counter in
`exfat_zeroed_cluster()` changes from a signed 32-bit `int` to `sector_t`,
preventing overflow on partitions large enough to cross the 2^31-sector
(~1.1 TB, at 512-byte sectors) boundary.

## What this repository adds

The baseline module packages upstream 6.0.0. The optional [6.0.0-vdl1](vdl/)
build adapts Yuezhang Mo's [DataLength change](https://github.com/namjaejeon/linux-exfat-oot/commit/202e869be5b5b638340d2b39ae098ced0f520e15)
and [deferred extension](https://github.com/namjaejeon/linux-exfat-oot/commit/f21584e8ba4605bbe23a87ba2fb7c51f2f95311a)
to the Linux 5.4 buffer-head and page interfaces. See the
[mainline change](https://github.com/torvalds/linux/commit/f55c096f62f100aa9f5f48d86e1b6846ecbd67e7).
The [local patch](vdl/exfat-6.0.0-vdl1.patch) includes partial-sector
handling, conservative mmap and direct I/O behavior, and a load-time
`lazy_extend` switch.

## Original 6.0.0 build

| Item | Value |
|---|---|
| Source | linux-exfat-oot tag `6.0.0` |
| Commit | `bed6b023a135dcecd07cfac21ccfa4ef7b3ef7b6` |
| Kernel built against | linux-5.4.238 (kernel.org), arm64 |
| Target device | GL.iNet GL-MT6000 (Flint 2) |
| Target firmware | GL.iNet 4.8.4 |
| vermagic | `5.4.238 SMP mod_unload aarch64` |
| srcversion | `FB95152C6D726BE4D3D782B` |
| sha256 (stripped) | `edcf4b4a3dbc95f2c4fb4e02e95f97cf5b0cd72b1d2eb10e655a46b77aa28660` |

## Optional 6.0.0-vdl1 build

Same upstream base, kernel and target as above, plus the local patch.

| Item | Value |
|---|---|
| srcversion | `E6798FFBDE7EF517CA05703` |
| SHA-256 of the [release asset](vdl/SHA256SUMS) | `85879fa9e2958ccd8542417774118b48f6d6eeb107a9f26c8a649148683ba65d` |
| SHA-256 of the kernel config used for verification | `2953054a4fb22eb0f7755df9f26501470ee5aa7c5142c866c3b6c229224cd002` |
| Build | [scripts/build-vdl.sh](scripts/build-vdl.sh), cross GCC 13.3.0, binutils 2.47 |

## License

Because the compiled module is a derivative work of the GPLv2-licensed
linux-exfat-oot driver, this repository is distributed under the
**GNU General Public License, version 2**. See [LICENSE](../LICENSE).

The driver's own copyright and license notices remain with upstream; nothing
here supersedes them.

## Upstream links

- Driver: https://github.com/namjaejeon/linux-exfat-oot
- CVE record: https://nvd.nist.gov/vuln/detail/CVE-2022-48665
- Mainline fix commit: search `2e9ceb6728f1` at https://git.kernel.org
