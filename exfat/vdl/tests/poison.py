# SPDX-License-Identifier: GPL-2.0-only
"""Put stale data past the 713-byte prefix in a disposable guest image."""
from pathlib import Path
from struct import unpack_from
import sys


def check(condition):
    if not condition:
        raise ValueError("Unexpected test image or exFAT layout")


def main(path):
    check(path.name == "disk.img" and not path.is_symlink() and path.is_file())
    size = path.stat().st_size
    check(size == 128 * 1024**2)
    with path.open("r+b") as disk:
        boot = disk.read(512)
        check(boot[3:11] == b"EXFAT   " and boot[108] in (9, 12))
        sector = 1 << boot[108]
        cluster = sector << boot[109]
        check(cluster == 128 * 1024)
        heap = unpack_from("<I", boot, 88)[0] * sector
        root = unpack_from("<I", boot, 96)[0]
        disk.seek(heap + (root - 2) * cluster)
        directory = disk.read(cluster)
        # This fixture has short ASCII names and a single root cluster.
        for pos in range(0, len(directory) - 95, 32):
            if directory[pos] != 0x85 or directory[pos + 32] != 0xC0:
                continue
            stream = pos + 32
            if directory[stream + 3] != 1 or directory[pos + 66:pos + 68] != b"a\x00":
                continue
            valid = unpack_from("<Q", directory, stream + 8)[0]
            first, length = unpack_from("<IQ", directory, stream + 20)
            print(f"Stream a: VDL={valid} DataLength={length} sector={sector}")
            check(valid == 713 and length == 2097152)
            start = heap + (first - 2) * cluster
            check(heap <= start and start + cluster <= size)
            disk.seek(start)
            check(disk.read(valid) == b"\x51" * valid)
            disk.write(b"\xa5" * (cluster - valid))
            return
        raise ValueError("Missing test file a")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
