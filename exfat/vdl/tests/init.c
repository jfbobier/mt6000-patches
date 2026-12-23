// SPDX-License-Identifier: GPL-2.0-or-later
/* Only for the isolated ARM64 QEMU guest in guest.sh. */
#define _GNU_SOURCE
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/mount.h>
#include <sys/mman.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <stdlib.h>
#include <stdio.h>
#include <errno.h>
#include <string.h>
#include <stdint.h>
#define MB 1048576
#define FILE1 "/mnt/a"
#define OK(x)                                                                  \
	do {                                                                   \
		if (!(x)) {                                                    \
			printf("FAIL %d %s errno=%d %s\n", __LINE__, #x,       \
			       errno, strerror(errno));                        \
			stop(1);                                               \
		}                                                              \
	} while (0)
static void stop(int fail)
{
	sync();
	if (!fail)
		puts("PASS complete");
	fflush(stdout);
	reboot(RB_POWER_OFF);
	for (;;)
		pause();
}

static void disk(void)
{
	OK(mount("/dev/vda", "/mnt", "exfat", MS_NOATIME, "iocharset=utf8") ==
	   0);
}

static void remount(void)
{
	sync();
	OK(!umount("/mnt"));
	disk();
}

static unsigned long sectors(void)
{
	FILE *s = fopen("/sys/block/vda/stat", "r");
	unsigned long n = 0;
	OK(s);
	OK(fscanf(s, "%*u%*u%*u%*u%*u%*u%lu", &n) == 1);
	fclose(s);
	return n;
}

static unsigned char buf[MB] __attribute__((aligned(4096)));
static unsigned char ref[4 * MB];
static void check(int fd, int n)
{
	struct stat st;
	OK(!fstat(fd, &st));
	if (st.st_size != n)
		printf("got length %ld expected %d\n", st.st_size, n);
	OK(st.st_size == n);
	for (int i = 0; i < n; i += MB) {
		int piece = (n - i > MB) ? MB : n - i;
		OK(pread(fd, buf, piece, i) == piece);
		for (int j = 0; j < piece; j++)
			if (buf[j] != ref[i + j]) {
				printf("mismatch offset %d got %02x expected %02x\n",
				       i + j, buf[j], ref[i + j]);
				stop(1);
			}
	}
}

static int restart(int fd, const char *path)
{
	OK(!fsync(fd));
	OK(!close(fd));
	remount();
	fd = open(path, O_RDWR);
	OK(fd >= 0);
	return fd;
}

static void put(int fd, int p, int n, int c)
{
	memset(ref + p, c, n);
	OK(pwrite(fd, ref + p, n, p) == n);
}

static void basic(int baseline)
{
	int fd = open(FILE1, O_CREAT | O_RDWR | O_EXCL, 0666);
	OK(fd >= 0);
	sync();
	unsigned long a = sectors();
	OK(!ftruncate(fd, 32 * MB));
	OK(!fsync(fd));
	sync();
	unsigned long b = sectors();
	printf("32 MiB ftruncate sectors=%lu\n", b - a);
	if (!baseline)
		OK(b - a < 4096);
	fd = restart(fd, FILE1);
	struct stat st;
	OK(!fstat(fd, &st));
	OK(st.st_size == 32 * MB);
	OK(st.st_blocks >= 65536);
	for (int i = 0; i < 32; i++) {
		OK(pread(fd, buf, MB, i * MB) == MB);
		OK(!memcmp(buf, ref, MB));
	}
	sync();
	a = sectors();
	memset(buf, 0x3d, MB);
	for (int i = 0; i < 32; i++)
		OK(pwrite(fd, buf, MB, i * MB) == MB);
	OK(!fsync(fd));
	sync();
	b = sectors();
	printf("32 MiB sequential payload sectors=%lu\n", b - a);
	fd = restart(fd, FILE1);
	memset(ref, 0x3d, MB);
	for (int i = 0; i < 32; i++) {
		OK(pread(fd, buf, MB, i * MB) == MB);
		OK(!memcmp(buf, ref, MB));
	}
	OK(!close(fd));
	OK(!unlink(FILE1));
	memset(ref, 0, sizeof ref);
	puts("PASS growth, zero reads, sequential fill and cold verification");
}

static void pieces(void)
{
	for (int flush = 0; flush < 2; flush++) {
		int fd = open(FILE1, O_CREAT | O_EXCL | O_RDWR, 0666);
		OK(fd >= 0);
		sync();
		unsigned long before = sectors();
		OK(!ftruncate(fd, 32 * MB));
		OK(!fsync(fd));
		sync();
		for (int i = 0; i < 32; i++) {
			int piece = (17 * i + 11) % 32;
			memset(buf, piece + 1, MB);
			OK(pwrite(fd, buf, MB, piece * MB) == MB);
			if (flush)
				OK(!fsync(fd));
		}
		OK(!fsync(fd));
		sync();
		printf("32 MiB reordered incl. size, %s sectors=%lu\n",
		       flush ? "fsync each piece" : "fsync at end",
		       sectors() - before);
		fd = restart(fd, FILE1);
		for (int i = 0; i < 32; i++) {
			memset(ref, i + 1, MB);
			OK(pread(fd, buf, MB, i * MB) == MB);
			OK(!memcmp(ref, buf, MB));
		}
		OK(!close(fd));
		OK(!unlink(FILE1));
		memset(ref, 0, sizeof ref);
	}
	puts("PASS reordered 1 MiB pieces");
}

static void large(void)
{
	off_t n = 1200LL << 30;
	int fd = open(FILE1, O_CREAT | O_RDWR | O_EXCL, 0666);
	OK(fd >= 0);
	OK(!ftruncate(fd, n));
	fd = restart(fd, FILE1);
	struct stat st;
	OK(!fstat(fd, &st));
	OK(st.st_size == n);
	OK(st.st_blocks == n / 512);
	OK(pread(fd, buf, 4096, n - 4096) == 4096);
	OK(!memcmp(ref, buf, 4096));
	puts("PASS 1200 GiB allocation and cold zero read");
	OK(!mkdir("/mnt/late", 0777));
	int f2 = open("/mnt/late/q", O_CREAT | O_RDWR | O_EXCL, 0666);
	OK(f2 >= 0);
	put(f2, 0, 8221, 0xf4);
	OK(!close(fd));
	f2 = restart(f2, "/mnt/late/q");
	check(f2, 8221);
	OK(!close(f2));
	puts("PASS new directory and file after the large allocation");
}

static void cold(void)
{
	int fd = open(FILE1, O_RDWR);
	OK(fd >= 0);
	int n = 2 * MB;
	memset(ref, 0x51, 713);
	check(fd, n);
	fd = restart(fd, FILE1);
	int direct = open(FILE1, O_DIRECT | O_RDONLY);
	OK(direct >= 0);
	OK(pread(direct, buf, 512, 0) == 512);
	OK(!memcmp(buf, ref, 512));
	OK(!close(direct));
	fd = restart(fd, FILE1);
	put(fd, 724, 6, 0x93);
	fd = restart(fd, FILE1);
	check(fd, n);
	puts("PASS stale suffix hidden on cold read, direct read and partial write");
	OK(!ftruncate(fd, n + 13));
	fd = restart(fd, FILE1);
	check(fd, n + 13);
	OK(!close(fd));
	puts("PASS lazy_extend=0 can reopen and extend a partial file");
}

static void test(void);

int main(void)
{
	if (getpid() != 1) {
		fprintf(stderr, "Run only as init in the test guest.\n");
		return 1;
	}
	setbuf(stdout, NULL);
	setbuf(stderr, NULL);
	puts("guest started");
	OK(!mount("devtmpfs", "/dev", "devtmpfs", 0, 0));
	OK(!mount("proc", "/proc", "proc", 0, 0));
	OK(!mount("sysfs", "/sys", "sysfs", 0, 0));
	int mod = open("/exfat.ko", O_RDONLY);
	OK(mod >= 0);
	OK(!syscall(SYS_finit_module, mod,
		    !access("/cold", F_OK) ? "lazy_extend=0" : "", 0));
	close(mod);
	for (int i = 0; i < 50 && access("/dev/vda", F_OK); i++)
		usleep(100000);
	disk();
	int baseline = !access("/baseline", F_OK);
	if (!access("/large", F_OK))
		large();
	else if (!access("/cold", F_OK))
		cold();
	else if (!access("/pieces", F_OK))
		pieces();
	else {
		basic(baseline);
		if (!baseline)
			test();
	}
	sync();
	OK(!umount("/mnt"));
	stop(0);
}

static void test(void)
{
	int fd = open(FILE1, O_RDWR | O_CREAT | O_EXCL, 0666);
	OK(fd >= 0);
	int n = 2 * MB + 953;
	OK(!ftruncate(fd, n));
	put(fd, 0, 713, 0x7e);
	fd = restart(fd, FILE1);
	check(fd, n);
	fd = restart(fd, FILE1);
	put(fd, 727, 137, 0x5b);
	fd = restart(fd, FILE1);
	check(fd, n);
	int direct = open(FILE1, O_DIRECT | O_RDWR);
	OK(direct >= 0);
	OK(pread(direct, buf, 8192, 0) == 8192);
	OK(!memcmp(buf, ref, 8192));
	memset(buf, 0xfb, 4096);
	OK(pwrite(direct, buf, 4096, 8192) == 4096);
	memset(ref + 8192, 0xfb, 4096);
	OK(!close(direct));
	fd = restart(fd, FILE1);
	check(fd, n);
	puts("PASS partial sector, direct read and write");
	unsigned char *p = mmap(NULL, n, PROT_READ, MAP_PRIVATE, fd, 0);
	OK(p != MAP_FAILED);
	OK(!memcmp(p, ref, n));
	OK(!munmap(p, n));
	puts("PASS private mmap");
	sync();
	unsigned long a = sectors();
	put(fd, MB + 8, 337, 0x24);
	OK(!fsync(fd));
	sync();
	printf("forward gap sectors=%lu\n", sectors() - a);
	put(fd, 716, 7, 0xe0);
	fd = restart(fd, FILE1);
	check(fd, n);
	OK(!ftruncate(fd, 173));
	memset(ref + 173, 0, n - 173);
	OK(!ftruncate(fd, n));
	fd = restart(fd, FILE1);
	check(fd, n);
	OK(!ftruncate(fd, 5099));
	OK(!ftruncate(fd, n));
	fd = restart(fd, FILE1);
	check(fd, n);
	OK(!rename(FILE1, "/mnt/b"));
	fd = restart(fd, "/mnt/b");
	check(fd, n);
	int fd2 = open(FILE1, O_RDWR | O_CREAT | O_EXCL, 0666);
	OK(fd2 >= 0);
	OK(!ftruncate(fd2, MB));
	close(fd2);
	OK(!rename("/mnt/b", FILE1));
	fd = restart(fd, FILE1);
	check(fd, n);
	puts("PASS out of order, shrink/regrow, rename and replace");
	p = mmap(NULL, 3 * MB, PROT_READ, MAP_SHARED, fd, 0);
	OK(p != MAP_FAILED);
	OK(!mprotect(p, 3 * MB, PROT_READ | PROT_WRITE));
	OK(!memcmp(p, ref, n));
	p[n - 3] = ref[n - 3] = 0x99;
	OK(!ftruncate(fd, 3 * MB));
	n = 3 * MB;
	OK(!memcmp(p, ref, n));
	p[n - 1] = ref[n - 1] = 0xab;
	OK(!msync(p, n, MS_SYNC));
	OK(!munmap(p, n));
	fd = restart(fd, FILE1);
	check(fd, n);
	puts("PASS mprotect, shared writable mmap and growth");
	OK(!ftruncate(fd, 0));
	memset(ref, 0, sizeof ref);
	OK(!ftruncate(fd, 128 * 1024));
	put(fd, 0, 33, 0x12);
	fd2 = open("/mnt/c", O_RDWR | O_CREAT | O_EXCL, 0666);
	OK(fd2 >= 0);
	OK(!ftruncate(fd2, MB));
	OK(!close(fd2));
	OK(!ftruncate(fd, MB + 15));
	put(fd, MB + 7, 4, 0x23);
	fd = restart(fd, FILE1);
	check(fd, MB + 15);
	OK(!ftruncate(fd, MB * 2));
	fd = restart(fd, FILE1);
	check(fd, MB * 2);
	int app = open(FILE1, O_APPEND | O_WRONLY);
	OK(app >= 0);
	OK(write(app, "abc", 3) == 3);
	OK(!close(app));
	memcpy(ref + MB * 2, "abc", 3);
	put(fd, 2 * MB + 4511, 3, 0x65);
	fd = restart(fd, FILE1);
	check(fd, 2 * MB + 4514);
	OK(ftruncate(fd, 256 * MB) == -1 && errno == EFBIG);
	fd2 = open("/mnt/c", O_RDWR);
	OK(fd2 >= 0);
	OK(!ftruncate(fd2, 32 * MB));
	OK(!close(fd2));
	OK(ftruncate(fd, 110 * MB) == -1 && errno == ENOSPC);
	fd = restart(fd, FILE1);
	check(fd, 2 * MB + 4514);
	puts("PASS interleaved allocation, append, pwrite past EOF and ENOSPC");
	uint32_t seed = 134568;
	n = 2 * MB + 4514;
	for (int i = 0; i < 190; i++) {
		seed = seed * 1664525u + 1013904223u;
		int off = seed % (MB + 211);
		if (i % 5 == 0) {
			OK(!ftruncate(fd, off));
			if (off < n)
				memset(ref + off, 0, n - off);
			n = off;
		} else {
			int k = (seed >> 17) + 1;
			put(fd, off, k, (i % 254) + 1);
			if (n < off + k)
				n = off + k;
		}
		if (i % 15 == 0)
			fd = restart(fd, FILE1);
		check(fd, n);
	}
	fd = restart(fd, FILE1);
	check(fd, n);
	puts("PASS 190 deterministic resize / pwrite operations");
	OK(!ftruncate(fd, 0));
	OK(!ftruncate(fd, MB));
	memset(ref, 0, sizeof ref);
	pid_t kid = fork();
	OK(kid >= 0);
	if (!kid) {
		memset(buf, 0x16, 4096);
		for (int i = 0; i < 128; i++)
			if (pwrite(fd, buf, 4096, i * 8192) != 4096)
				_exit(1);
		_exit(0);
	}
	for (int i = 127; i >= 0; i--)
		put(fd, i * 8192 + 4096, 4096, 0x36);
	int status;
	OK(waitpid(kid, &status, 0) == kid);
	OK(status == 0);
	for (int i = 0; i < 128; i++)
		memset(ref + i * 8192, 0x16, 4096);
	fd = restart(fd, FILE1);
	check(fd, MB);
	puts("PASS concurrent disjoint writers");
	OK(!ftruncate(fd, 0));
	OK(!ftruncate(fd, 2 * MB));
	put(fd, 0, 713, 0x51);
	fd = restart(fd, FILE1);
	OK(!close(fd));
	puts("PASS saved 713 valid bytes in 2 MiB file");
}
