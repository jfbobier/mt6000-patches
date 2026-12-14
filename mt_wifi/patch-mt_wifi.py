#!/usr/bin/env python3
"""patch-mt_wifi.py - apply two small fixes to GL.iNet's stock mt_wifi.ko.

Target: GL-MT6000 (Flint 2), GL.iNet firmware 4.8.4, kernel 5.4.238, the
mt_wifi.ko whose SHA-256 is STOCK_SHA256 below. Nothing else is supported:
the script refuses to touch any other file.

Usage:
    python3 -I patch-mt_wifi.py /path/to/stock/mt_wifi.ko  patched-output.ko

It never modifies its input. Every instruction it replaces is first checked
against the exact bytes expected there; any mismatch aborts without writing.

License: GPL-2.0-or-later (see ../LICENSE). No warranty. See ../README.md.
"""
import hashlib
import struct
import sys

STOCK_SHA256 = "20fd100a570ea4bb52894e0e9061fab4ebf3938a0001838680191eb71703bcd0"
PATCHED_SHA256 = "5579b04b835a82f7acf534090cb58ce7b5d25654106b58840665eb155dc6e018"

# (address inside .text, expected stock word, replacement word, meaning)
# AArch64 instructions are 32-bit little-endian words.
PATCHES = [
    # --- Fix 1: WPS information element no longer skips RSN validation ------
    (0x5CF10, 0x394A4EC1, 0x52800001,
     "ldrb w1,[x22,#659]  ->  mov w1,#0"),
    # --- Fix 2: NULL check in build_owe_dh_ie() (0x2d19b8) ------------------
    (0x2D19E4, 0xB90047FF, 0xF90027FF,
     "str wzr,[sp,#68]    ->  str xzr,[sp,#72]   (moved up)"),
    # 0x2d19e8 (ldr x20,[x4,#4400]) is unchanged and is verified below.
    (0x2D19EC, 0xF90027FF, 0xB40004F4,
     "str xzr,[sp,#72]    ->  cbz x20,0x2d1a88   (return 0 if group is NULL)"),
]
UNCHANGED = [(0x2D19E8, 0xF9489894, "ldr x20,[x4,#4400]")]


def text_section_offset(elf: bytes) -> int:
    """File offset of the .text section of a 64-bit little-endian ELF."""
    if elf[:4] != b"\x7fELF" or elf[4] != 2 or elf[5] != 1:
        raise SystemExit("not a 64-bit little-endian ELF file")
    e_shoff, = struct.unpack_from("<Q", elf, 0x28)
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", elf, 0x3A)

    def shdr(i):
        base = e_shoff + i * e_shentsize
        name, = struct.unpack_from("<I", elf, base)
        off, = struct.unpack_from("<Q", elf, base + 0x18)
        return name, off

    strtab = shdr(e_shstrndx)[1]
    for i in range(e_shnum):
        name, off = shdr(i)
        end = elf.index(b"\0", strtab + name)
        if elf[strtab + name:end] == b".text":
            return off
    raise SystemExit("no .text section found")


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    data = bytearray(open(src, "rb").read())

    digest = hashlib.sha256(data).hexdigest()
    if digest != STOCK_SHA256:
        print(f"REFUSING: input sha256 is {digest}\n"
              f"          expected     {STOCK_SHA256}\n"
              "This patch only fits that exact build. Re-derive the offsets for\n"
              "your build (see README.md) instead of forcing it.")
        return 1

    base = text_section_offset(bytes(data))
    word = lambda a: struct.unpack_from("<I", data, base + a)[0]

    for addr, want, what in UNCHANGED:
        if word(addr) != want:
            print(f"REFUSING: unexpected word at {addr:#x} ({what})")
            return 1
    for addr, old, new, what in PATCHES:
        if word(addr) != old:
            print(f"REFUSING: {addr:#x} holds {word(addr):#010x}, expected {old:#010x}")
            return 1
    for addr, old, new, what in PATCHES:
        struct.pack_into("<I", data, base + addr, new)
        print(f"patched {addr:#08x}: {old:#010x} -> {new:#010x}   {what}")

    out = hashlib.sha256(data).hexdigest()
    if out != PATCHED_SHA256:
        print(f"REFUSING to write: result sha256 {out} is not the tested build")
        return 1
    with open(dst, "wb") as f:
        f.write(data)
    print(f"wrote {dst}\nsha256 {out}  (matches the build tested on a real Flint 2)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
