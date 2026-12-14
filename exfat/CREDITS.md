# Credits and provenance

## The driver

The exFAT driver in this repository is
**[linux-exfat-oot](https://github.com/namjaejeon/linux-exfat-oot)**, the
out-of-tree build of the Linux exFAT filesystem, maintained by
**Namjae Jeon** and contributors. All credit for the driver belongs to its
upstream authors. This repository does not modify the driver source.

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

Only packaging: documentation, build/verification scripts, and a compiled
binary of **unmodified** upstream tag 6.0.0. No changes to driver behaviour.

## Build provenance for the prebuilt binary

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
