# mt6000-patches

Unofficial, community patches for the **GL.iNet GL-MT6000 ("Flint 2")** on
firmware **4.8.4** (kernel 5.4.238), for bugs GL.iNet has not fixed.

> ## ⚠ Use at your own risk
>
> These are **third-party, unofficial** changes to kernel modules and drivers.
> They run with full kernel privilege. They are tested on exactly one device
> and one firmware build, by one person, and come with **no warranty**.
>
> - They fit **one exact firmware build**. A GL.iNet firmware update overwrites
>   them, and they must not be forced onto any other build.
> - A bad kernel module can lose data or take your Wi-Fi down. Keep a backup
>   and a known-good copy of the original file before changing anything.
> - Installing them probably voids any support from GL.iNet.
> - Read each patch's README **before** applying it. Prefer building or
>   patching the files yourself, and checking the result, to trusting a binary
>   from a stranger (that includes this repository).

## Patches

| Patch | Fixes | Kind |
|---|---|---|
| [`exfat/`](exfat/) | exFAT driver integer overflow ([CVE-2022-48665](https://nvd.nist.gov/vuln/detail/CVE-2022-48665)): directory entries are silently corrupted once a large exFAT disk passes ~1.1 TB | data corruption |
| [`exfat/vdl/`](exfat/vdl/) | Optional 6.0.0-vdl1 build that defers zero writes during regular file growth and keeps the overflow fix. [Read the downgrade warning](exfat/vdl/#recovery). | storage performance |
| [`mt_wifi/`](mt_wifi/) | Two bugs in MediaTek's proprietary `mt_wifi` Wi-Fi driver: a Wi-Fi password bypass (via the WPS element) and a pre-authentication router reboot | **security** |

The exFAT fix is a data-integrity fix, not a security fix. The `mt_wifi` patch
is a security mitigation and only a **partial** one: most of the issues
reported in that driver are still open (see [`mt_wifi/README.md`](mt_wifi/README.md)).

## Why this exists

GL.iNet's firmware ships these drivers, and the fixes had not reached it. Both
patches were made for one person's own router, and are shared in case they
help someone else in the same position, with the risks above spelled out.

This repository was previously named `exfat-mt6000-fix`; the old URL redirects.

## License

GPL-2.0, see [LICENSE](LICENSE), for everything written here (scripts,
documentation, and the rebuilt exFAT driver, which is GPL software).

The **`mt_wifi.ko.patched` release asset is different**: it is MediaTek's
proprietary `mt_wifi` driver as shipped by GL.iNet, with 9 bytes changed. It is
**not** GPL, no license to it is granted by this repository, and it is shared
only as a convenience for owners of that exact firmware build, who already hold
the original file. The repository tree itself contains no MediaTek or GL.iNet
binary; the patch script is the source of truth.
