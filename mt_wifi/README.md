# mt_wifi: partial fix for the Flint 2 Wi-Fi driver

> **Unofficial and at your own risk.** Read [../README.md](../README.md) first.
> This edits a proprietary kernel module's machine code. It was applied to one
> router and has **not** been tested against the actual attacks.

GL.iNet's stock firmware drives the Wi-Fi radios with MediaTek's closed
`mt_wifi` driver, which runs authentication and the 4-way handshake inside the
kernel (there is no hostapd). A public write-up of its flaws:
<https://subjective.work/blog/saenguine/en.html> (published without prior
coordination with the vendor). Please read it for the full list and credit.
The author reported none of items 1, 2, 4, 7 or 8 as fixed in the firmware
images they examined.

This directory patches **two** of them, chosen because they are small enough
to understand completely.

## What it fixes

| Write-up item | Problem | This patch |
|---|---|---|
| **1a / 1b** (auth bypass) | An association request carrying a WPS vendor element (`dd 04 00 50 f2 04`) skips RSN validation, with or without WPS enabled. That is the first step to joining a WPA2 network without the password. | The station entry no longer takes the "WPS client" flag straight from the parsed element. The flag is only set by the existing legitimate path (no RSN element **and** WPS configured), so a normal association is always RSN-validated. |
| **7a** (reboot) | `build_owe_dh_ie()` dereferences a NULL group pointer when an association lists the OWE AKM without a Diffie-Hellman element. Two frames reboot the router. | NULL check, returning 0 (no element built) as the function's existing out-of-memory path does. |

Net change: **3 AArch64 instruction words (9 bytes)**. See `patch-mt_wifi.py`
for the exact before and after.

### Side effects

- **WPS enrollment on the AP stops working** (it was the thing being skipped).
  Nobody who has WPS off will notice.
- OWE (Enhanced Open) association attempts that omit the DH element now get no
  DH element in the reply, instead of crashing the router.

## What it does NOT fix

Still open, and **not** addressed here: the unauthenticated plaintext frame
injection (item 3, CVE-2025-20674), the NULL dereference in `WPABuildPairMsg4()`
(7b), the client-disconnect issues (6a/6b), the WPA3 key-recovery issues
(2, 4, 5), the PMF action-frame bypass (8), and the dozens of further issues in
the write-up. The attack range is limited to someone within Wi-Fi range of the
router. If you want the Wi-Fi surface gone, turn the router's radios off and
use another access point, or flash OpenWrt with the open `mt76` driver (the
write-up's recommendation).

## Applies to exactly this build

| | |
|---|---|
| Device | GL-MT6000 (Flint 2) |
| Firmware | GL.iNet 4.8.4 (kernel `5.4.238`, aarch64) |
| File | `/lib/modules/5.4.238/mt_wifi.ko` |
| Stock SHA-256 | `20fd100a570ea4bb52894e0e9061fab4ebf3938a0001838680191eb71703bcd0` |
| Patched SHA-256 | `5579b04b835a82f7acf534090cb58ce7b5d25654106b58840665eb155dc6e018` |

Check your stock file against the hash above (`sha256sum /lib/modules/5.4.238/mt_wifi.ko`
on the router; note that `/rom/lib/modules/...` is the pristine copy). If it
differs, **stop**: the offsets will be wrong. The module is not stripped, so
`aarch64-linux-gnu-objdump -d` shows the function names (`build_owe_dh_ie`, and
the association handler that the symbol table mislabels as
`IAPP_L2_Update_Frame_Send`) if you want to re-derive the fix for another build.

## Two ways to get the patched module

**A. Patch it yourself (preferred).** `patch-mt_wifi.py` below. You start from
your own router's file and can inspect exactly what changes.

**B. Download the ready-made file from the
[Releases page](https://github.com/jfbobier/mt6000-patches/releases)**
(`mt_wifi.ko.patched`). It is the output of option A, byte for byte. It is
**only** valid if your router's stock module has the SHA-256 listed above;
compare before you install. The file is deliberately **not** named
`mt_wifi.ko`: you must rename it and copy it into place yourself (step 4
below), so nothing can install it by accident.

A kernel version match is **not** enough. `mt_wifi.ko` is a vendor binary that
GL.iNet rebuilds with each firmware release, and it must match its sibling
modules (`mtkhnat`, `conninfra`, `mtk_warp`). Unlike the exFAT module, it is not
rebuilt from source here. Other firmware versions *may* ship a byte-identical
`mt_wifi.ko`, but that is unverified: check the hash.

## Apply

```sh
# 1. copy the PRISTINE module off the router
scp router:/rom/lib/modules/5.4.238/mt_wifi.ko stock-mt_wifi.ko

# 2. patch (refuses on any other file; never touches its input)
python3 -I patch-mt_wifi.py stock-mt_wifi.ko patched-mt_wifi.ko

# 3. confirm it, by eye, with a disassembler
aarch64-linux-gnu-objdump -d --start-address=0x2d19e0 --stop-address=0x2d19f8 patched-mt_wifi.ko
aarch64-linux-gnu-objdump -d --start-address=0x5cf0c  --stop-address=0x5cf18  patched-mt_wifi.ko

# 4. on the router: keep the original, install, reboot
ssh router 'cp /rom/lib/modules/5.4.238/mt_wifi.ko /root/mt_wifi.ko.orig'
scp patched-mt_wifi.ko router:/lib/modules/5.4.238/mt_wifi.ko
ssh router reboot
```

After the reboot check `lsmod | grep mt_wifi`, that your SSID is up, and a
client can connect.

## Recovery

If Wi-Fi does not come back, the router's wired LAN and SSH still work (the
module only drives the radios):

```sh
cp /root/mt_wifi.ko.orig /lib/modules/5.4.238/mt_wifi.ko && reboot
```

If you cannot do that, a factory reset or a firmware reflash restores the
stock module. A firmware update also silently **removes** this patch.

## Status

- Module loads on a real GL-MT6000 and the 5 GHz AP comes up; no kernel
  oops in the log. Used on a WPA2-PSK network with WPS disabled.
- **Not verified:** that the auth bypass is actually closed against a live
  attack, or that every client type still associates. Please report results.

## Credit

All vulnerability research is from the write-up linked above. The only thing
added here is the small patch.
