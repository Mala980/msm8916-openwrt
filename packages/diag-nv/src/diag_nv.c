// SPDX-License-Identifier: GPL-2.0-only
/*
 * diag_nv - read or write a Qualcomm modem NV item by ID over the SMD DIAG
 * channel (/dev/rpmsg0), using the classic QCDM DIAG commands 0x26
 * (NV_READ_F) and 0x27 (NV_WRITE_F).
 *
 * Requests are raw DIAG messages (no HDLC framing):
 *   cmd(1) | item(2 LE) | data[128] | status(2 LE) = 133 bytes
 * Responses carry the same shape; trailing status 0x0000 is success and
 * 0x0042 means the service programming (SP) lock is active.
 */
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define DEV_PATH      "/dev/rpmsg0"
#define NV_DATA_SIZE  128
#define NV_PKT_SIZE   (1 + 2 + NV_DATA_SIZE + 2)
#define DIAG_NV_READ_F  0x26
#define DIAG_NV_WRITE_F 0x27
#define NV_TXN_TIMEOUT_MS 4000

static int g_fd = -1;

static int open_dev(void)
{
	if (g_fd >= 0)
		return 0;
	g_fd = open(DEV_PATH, O_RDWR);
	if (g_fd < 0) {
		fprintf(stderr, "open(%s): %s\n", DEV_PATH, strerror(errno));
		return -1;
	}
	return 0;
}

static uint64_t now_ns(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int read_msg(unsigned char *buf, int bufsz, int timeout_ms)
{
	fd_set fds;
	struct timeval tv;
	int r;
	ssize_t n;

	FD_ZERO(&fds);
	FD_SET(g_fd, &fds);
	tv.tv_sec = 0;
	tv.tv_usec = timeout_ms * 1000;

	r = select(g_fd + 1, &fds, NULL, NULL, &tv);
	if (r <= 0)
		return 0;

	n = read(g_fd, buf, bufsz);
	if (n < 0) {
		fprintf(stderr, "read: %s\n", strerror(errno));
		return -1;
	}
	return (int)n;
}

static int txn(unsigned char cmd, unsigned int item, const unsigned char *data,
	       unsigned char *out, int *status)
{
	unsigned char req[NV_PKT_SIZE];
	unsigned char buf[8192];
	uint64_t deadline;
	int skipped = 0;

	memset(req, 0, sizeof(req));
	req[0] = cmd;
	req[1] = item & 0xff;
	req[2] = (item >> 8) & 0xff;
	if (data)
		memcpy(req + 3, data, NV_DATA_SIZE);

	if (open_dev() < 0)
		return -1;

	if (write(g_fd, req, sizeof(req)) != (ssize_t)sizeof(req)) {
		fprintf(stderr, "write: %s\n", strerror(errno));
		return -1;
	}

	deadline = now_ns() + (uint64_t)NV_TXN_TIMEOUT_MS * 1000000ULL;
	for (;;) {
		uint64_t now = now_ns();
		int64_t remaining_ns = (int64_t)(deadline - now);
		int timeout_ms;
		int r;

		if (remaining_ns <= 0) {
			if (skipped)
				fprintf(stderr, "txn: gave up after skipping %d message(s)\n", skipped);
			return 0;
		}

		timeout_ms = (int)(remaining_ns / 1000000LL);
		if (timeout_ms > 250)
			timeout_ms = 250;
		if (timeout_ms <= 0)
			timeout_ms = 1;

		r = read_msg(buf, sizeof(buf), timeout_ms);
		if (r < 0)
			return -1;
		if (r == 0)
			continue;

		if (buf[0] != cmd) {
			skipped++;
			continue;
		}

		if (r > 132) {
			memcpy(out, buf + 3, NV_DATA_SIZE);
			*status = buf[131] | (buf[132] << 8);
			return r;
		}

		memset(out, 0, NV_DATA_SIZE);
		if (r > 3)
			memcpy(out, buf + 3, (size_t)(r - 3) > NV_DATA_SIZE ? NV_DATA_SIZE : (size_t)(r - 3));
		*status = -1;
		return -1;
	}
}

static void dump_nv(const unsigned char *buf)
{
	int off, i;

	for (off = 0; off < NV_DATA_SIZE; off += 16) {
		printf("%04x  ", off);
		for (i = 0; i < 16; i++)
			printf("%02x ", buf[off + i]);
		printf(" |");
		for (i = 0; i < 16; i++) {
			unsigned char c = buf[off + i];
			putchar(c >= 0x20 && c <= 0x7e ? c : '.');
		}
		puts("|");
	}
}

static int hexval(int c)
{
	if (c >= '0' && c <= '9')
		return c - '0';
	if (c >= 'a' && c <= 'f')
		return c - 'a' + 10;
	if (c >= 'A' && c <= 'F')
		return c - 'A' + 10;
	return -1;
}

static int parse_hex(const char *s, unsigned char *out, int max)
{
	int n = 0;

	while (*s) {
		int hi, lo;

		while (*s && (isspace((unsigned char)*s) || *s == ':' || *s == ',' || *s == '-'))
			s++;
		if (!*s)
			break;
		hi = hexval((unsigned char)*s++);
		if (hi < 0)
			return -1;
		while (*s && (isspace((unsigned char)*s) || *s == ':' || *s == ',' || *s == '-'))
			s++;
		if (*s)
			lo = hexval((unsigned char)*s++);
		else
			lo = 0;
		if (lo < 0)
			return -1;
		if (n < max)
			out[n++] = (unsigned char)((hi << 4) | lo);
		else
			return -1;
	}
	return n;
}

static int cmd_read(unsigned int item)
{
	unsigned char resp[NV_DATA_SIZE];
	int status = -1;
	int r;

	memset(resp, 0, sizeof(resp));
	r = txn(DIAG_NV_READ_F, item, NULL, resp, &status);
	if (r == 0) {
		printf("nvread %u (0x%x): TIMEOUT (no 0x26 reply)\n", item, item);
		return 1;
	}
	if (r < 0) {
		printf("nvread %u (0x%x): ERROR\n", item, item);
		return 1;
	}
	printf("nvread %u (0x%x): resp=%d bytes  status=0x%04x\n", item, item, r, status);
	if (status == 0x42)
		puts("  !! SP is LOCKED (0x42)");
	dump_nv(resp);
	return 0;
}

static int cmd_write(unsigned int item, const char *hex)
{
	unsigned char data[NV_DATA_SIZE];
	unsigned char resp[NV_DATA_SIZE];
	int status = -1;
	int r, n;

	memset(data, 0, sizeof(data));
	n = parse_hex(hex, data, sizeof(data));
	if (n <= 0) {
		fprintf(stderr, "bad hex\n");
		return 2;
	}
	if (n > NV_DATA_SIZE) {
		fprintf(stderr, "data too long (%d > 128)\n", n);
		return 2;
	}

	r = txn(DIAG_NV_WRITE_F, item, data, resp, &status);
	if (r <= 0) {
		printf("nvwrite %u: no 0x27 reply (r=%d)\n", item, r);
		return 1;
	}
	printf("nvwrite %u (0x%x): resp=%d status=0x%04x\n", item, item, r, status);
	if (status == 0x42) {
		puts("  !! SP is LOCKED (0x42) -- write refused");
		return 1;
	}

	memset(resp, 0, sizeof(resp));
	status = -1;
	r = txn(DIAG_NV_READ_F, item, NULL, resp, &status);
	if (r <= 0) {
		printf("  read-back failed (r=%d)\n", r);
		return 1;
	}
	printf("  read-back status=0x%04x\n", status);
	dump_nv(resp);
	if (memcmp(data, resp, NV_DATA_SIZE) == 0) {
		puts("  VERIFY: MATCH");
		return 0;
	}
	puts("  VERIFY: MISMATCH");
	return 1;
}

static int cmd_raw(const char *hex)
{
	unsigned char data[8192];
	unsigned char buf[8192];
	uint64_t deadline;
	int n, i;

	n = parse_hex(hex, data, sizeof(data));
	if (n <= 0) {
		fprintf(stderr, "bad hex\n");
		return 2;
	}
	if (open_dev() < 0)
		return 1;
	if (write(g_fd, data, n) != n) {
		fprintf(stderr, "write: %s\n", strerror(errno));
		return 1;
	}
	printf("sent %d bytes\n", n);

	deadline = now_ns() + 3000000000ULL;
	while (now_ns() < deadline) {
		int r = read_msg(buf, sizeof(buf), 250);

		if (r < 0)
			return 1;
		if (r == 0)
			continue;
		printf("resp(%d):\n", r);
		for (i = 0; i < r && i < 64; i++)
			printf(" %02x", buf[i]);
		printf("\n");
	}
	return 0;
}

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: %s read <item> | write <item> <hex> | raw <hex>\n", argv[0]);
		return 2;
	}

	if (strcmp(argv[1], "read") == 0 && argc > 2)
		return cmd_read((unsigned int)strtoul(argv[2], NULL, 0));

	if (strcmp(argv[1], "write") == 0 && argc > 3)
		return cmd_write((unsigned int)strtoul(argv[2], NULL, 0), argv[3]);

	if (strcmp(argv[1], "raw") == 0 && argc > 2)
		return cmd_raw(argv[2]);

	fprintf(stderr, "bad args\n");
	return 2;
}
