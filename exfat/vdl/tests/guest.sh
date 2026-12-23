# SPDX-License-Identifier: GPL-2.0-only
# Sourced by scripts/build-vdl.sh in a fresh, private build directory.
for tool in qemu-system-aarch64 mkfs.exfat fsck.exfat python3 timeout; do
    command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done

cp "$vdl/tests/init.c" .
kmake kvm tinyconfig
flags=()
for symbol in \
    64BIT ARM64 ARM_GIC ARM_GIC_V3 ARCH_VIRT OF MULTIUSER PRINTK TTY \
    SERIAL_AMBA_PL011 SERIAL_AMBA_PL011_CONSOLE BINFMT_ELF BINFMT_SCRIPT \
    BLK_DEV_INITRD RD_GZIP FUTEX SYSFS PROC_FS TMPFS SHMEM POSIX_TIMERS \
    DEVTMPFS DEVTMPFS_MOUNT FILE_LOCKING BLOCK BLK_DEV VIRTIO VIRTIO_MENU \
    VIRTIO_MMIO VIRTIO_BLK MODULES MODULE_UNLOAD NLS NLS_UTF8 NLS_CODEPAGE_437 \
    NLS_ISO8859_1 CRC32 CRC32_SLICEBY8 KALLSYMS BUG SMP BLK_DEV_BSG SYSCTL \
    COREDUMP AIO ADVISE_SYSCALLS MMU FHANDLE PRINTK_TIME UNIX98_PTYS \
    KERNEL_GZIP VM_EVENT_COUNTERS BASE_FULL SYSVIPC BLK_DEV_LOOP MISC_FILESYSTEMS \
    EXPORTFS UNICODE ARM_PSCI_FW RTC_CLASS RTC_DRV_PL031 EPOLL EVENTFD SIGNALFD \
    COMPAT_32BIT_TIME KERNEL_MODE_NEON HAVE_GENERIC_VDSO PAGE_COUNTER ARM64_4K_PAGES \
    SYSFS_SYSCALL PROC_SYSCTL STACKTRACE KALLSYMS_ALL FAT_FS VFAT_FS; do
    flags+=(-e "$symbol")
done
"$KS/scripts/config" --file kvm/.config "${flags[@]}" -d DEBUG_INFO -d WERROR --set-str LOCALVERSION ''
kmake kvm olddefconfig
kmake kvm Image modules
aarch64-linux-gnu-gcc -static -O2 -Wall -std=gnu11 -o init init.c

run_guest() {
    local name=$1 sector=$2 mode=$3
    local dir="run-$name-$sector-$mode"
    mkdir "$dir"
    cat > "$dir/list" <<LIST
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
dir /sys 755 0 0
dir /proc 755 0 0
dir /mnt 755 0 0
file /exfat.ko $name/exfat.ko 644 0 0
file /init init 755 0 0
LIST
    if [[ $name == base13 ]]; then echo 'file /baseline init.c 644 0 0' >> "$dir/list"; fi
    if [[ $mode != normal ]]; then echo "file /$mode init.c 644 0 0" >> "$dir/list"; fi
    kvm/usr/gen_init_cpio "$dir/list" > "$dir/initrd"
    if [[ $mode == cold ]]; then
        cp --reflink=auto "run-$name-$sector-normal/disk.img" "$dir/disk.img"
        python3 "$vdl/tests/poison.py" "$dir/disk.img" | tee "$dir/stream.log"
    else
        if [[ $mode == large ]]; then
            truncate -s $((3907029168 * 512)) "$dir/disk.img"
        else
            python3 - "$dir/disk.img" <<'PY'
import sys
with open(sys.argv[1], "xb") as disk:
    block = b"\xa5" * (1024 * 1024)
    for _ in range(128):
        disk.write(block)
PY
        fi
        mkfs.exfat -q -K -s "$sector" -c 128K "$dir/disk.img"
    fi
    echo "Testing $dir"
    timeout 180 qemu-system-aarch64 -M virt -cpu cortex-a53 -m 512 -smp 2 \
        -nodefaults -display none -serial stdio -no-reboot -nic none \
        -kernel kvm/arch/arm64/boot/Image -initrd "$dir/initrd" \
        -append 'console=ttyAMA0 panic=1 loglevel=5' \
        -drive file="$dir/disk.img",format=raw,if=none,id=disk \
        -device virtio-blk-device,drive=disk > "$dir/test.log" 2>&1 ||
        { tail -40 "$dir/test.log"; exit 1; }
    tail -25 "$dir/test.log"
    grep -q 'PASS complete' "$dir/test.log"
    if grep -E 'WARNING:|BUG:|Call trace:|FAIL|error \(' "$dir/test.log"; then exit 1; fi
    fsck.exfat -n "$dir/disk.img" | tee "$dir/fsck.log"
}

for name in base13 port13; do
    kmake kvm M="$PWD/$name" CONFIG_EXFAT_FS=m modules
    run_guest "$name" 512 normal
    run_guest "$name" 512 pieces
done
run_guest port13 512 cold
run_guest port13 4096 normal
run_guest port13 4096 cold
run_guest port13 512 large
echo "All eight guest runs passed."
