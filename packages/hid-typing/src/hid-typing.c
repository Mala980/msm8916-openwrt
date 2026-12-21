// SPDX-License-Identifier: GPL-2.0-only
/*
 * hid-typing - send keystrokes to a USB HID gadget keyboard (/dev/hidg0).
 *
 * The gadget exposes a boot-protocol keyboard interface: 8-byte reports with
 * [modifiers, reserved, key1..key6]. Printable ASCII is mapped with a US
 * keyboard layout (same as the firmware of a physical US keyboard).
 */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define DEFAULT_DEV "/dev/hidg0"
#define DEFAULT_DELAY_MS 12
#define MAX_DELAY_MS 60000

static int write_all(int fd, const unsigned char *buf, size_t len)
{
	while (len > 0) {
		ssize_t n = write(fd, buf, len);
		if (n < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		buf += n;
		len -= (size_t)n;
	}
	return 0;
}

static int send_report(int fd, unsigned char modifier, unsigned char usage)
{
	unsigned char report[8] = { modifier, 0, usage, 0, 0, 0, 0, 0 };
	return write_all(fd, report, sizeof(report));
}

static void delay_ms(int ms)
{
	if (ms > 0)
		usleep((useconds_t)ms * 1000u);
}

static int send_key(int fd, unsigned char modifier, unsigned char usage, int ms)
{
	if (send_report(fd, modifier, usage) < 0)
		return -1;
	delay_ms(ms);
	if (send_report(fd, 0, 0) < 0)
		return -1;
	delay_ms(ms);
	return 0;
}

/*
 * Map one character to a HID usage ID.
 * Returns 0 on success, 1 when the character should be skipped, -1 if it
 * cannot be represented with a US layout.
 */
static int map_char(unsigned char c, unsigned char *usage, unsigned char *shift)
{
	*shift = 0;

	if (c >= 'a' && c <= 'z') {
		*usage = (unsigned char)(0x04 + (c - 'a'));
		return 0;
	}
	if (c >= 'A' && c <= 'Z') {
		*usage = (unsigned char)(0x04 + (c - 'A'));
		*shift = 1;
		return 0;
	}
	if (c >= '1' && c <= '9') {
		*usage = (unsigned char)(0x1e + (c - '1'));
		return 0;
	}

	switch (c) {
	case '0': *usage = 0x27; return 0;
	case '!': *usage = 0x1e; *shift = 1; return 0;
	case '@': *usage = 0x1f; *shift = 1; return 0;
	case '#': *usage = 0x20; *shift = 1; return 0;
	case '$': *usage = 0x21; *shift = 1; return 0;
	case '%': *usage = 0x22; *shift = 1; return 0;
	case '^': *usage = 0x23; *shift = 1; return 0;
	case '&': *usage = 0x24; *shift = 1; return 0;
	case '*': *usage = 0x25; *shift = 1; return 0;
	case '(': *usage = 0x26; *shift = 1; return 0;
	case ')': *usage = 0x27; *shift = 1; return 0;
	case '-': *usage = 0x2d; return 0;
	case '_': *usage = 0x2d; *shift = 1; return 0;
	case '=': *usage = 0x2e; return 0;
	case '+': *usage = 0x2e; *shift = 1; return 0;
	case '[': *usage = 0x2f; return 0;
	case '{': *usage = 0x2f; *shift = 1; return 0;
	case ']': *usage = 0x30; return 0;
	case '}': *usage = 0x30; *shift = 1; return 0;
	case '\\': *usage = 0x31; return 0;
	case '|': *usage = 0x31; *shift = 1; return 0;
	case ';': *usage = 0x33; return 0;
	case ':': *usage = 0x33; *shift = 1; return 0;
	case '\'': *usage = 0x34; return 0;
	case '"': *usage = 0x34; *shift = 1; return 0;
	case '`': *usage = 0x35; return 0;
	case '~': *usage = 0x35; *shift = 1; return 0;
	case ',': *usage = 0x36; return 0;
	case '<': *usage = 0x36; *shift = 1; return 0;
	case '.': *usage = 0x37; return 0;
	case '>': *usage = 0x37; *shift = 1; return 0;
	case '/': *usage = 0x38; return 0;
	case '?': *usage = 0x38; *shift = 1; return 0;
	case ' ': *usage = 0x2c; return 0;
	case '\n': *usage = 0x28; return 0;
	case '\t': *usage = 0x2b; return 0;
	case '\b': *usage = 0x2a; return 0;
	case 0x1b: *usage = 0x29; return 0;
	case '\r':
		*usage = 0;
		return 1;
	default:
		return -1;
	}
}

struct named_key {
	const char *name;
	unsigned char usage;
};

static const struct named_key named_keys[] = {
	{ "enter",      0x28 },
	{ "return",     0x28 },
	{ "tab",        0x2b },
	{ "backspace",  0x2a },
	{ "bksp",       0x2a },
	{ "escape",     0x29 },
	{ "esc",        0x29 },
	{ "space",      0x2c },
	{ "up",         0x52 },
	{ "down",       0x51 },
	{ "left",       0x50 },
	{ "right",      0x4f },
	{ "home",       0x4a },
	{ "end",        0x4d },
	{ "delete",     0x4c },
	{ "del",        0x4c },
	{ "insert",     0x49 },
	{ "pageup",     0x4b },
	{ "pagedown",   0x4e },
	{ "capslock",   0x39 },
	{ "caps",       0x39 },
	{ "printscreen", 0x46 },
	{ "scrolllock", 0x47 },
	{ "pause",      0x48 },
	{ "f1",         0x3a },
	{ "f2",         0x3b },
	{ "f3",         0x3c },
	{ "f4",         0x3d },
	{ "f5",         0x3e },
	{ "f6",         0x3f },
	{ "f7",         0x40 },
	{ "f8",         0x41 },
	{ "f9",         0x42 },
	{ "f10",        0x43 },
	{ "f11",        0x44 },
	{ "f12",        0x45 },
};

static int lookup_named_key(const char *name)
{
	size_t i;

	for (i = 0; i < sizeof(named_keys) / sizeof(named_keys[0]); i++) {
		if (strcmp(name, named_keys[i].name) == 0)
			return named_keys[i].usage;
	}
	return -1;
}

struct text_buf {
	char *data;
	size_t len;
	size_t cap;
};

static int buf_append(struct text_buf *b, const char *s)
{
	size_t n = strlen(s);
	size_t need = b->len + n + 1;

	if (need > b->cap) {
		size_t cap = b->cap ? b->cap * 2 : 64;
		char *p;

		while (cap < need)
			cap *= 2;
		p = realloc(b->data, cap);
		if (!p)
			return -1;
		b->data = p;
		b->cap = cap;
	}
	memcpy(b->data + b->len, s, n + 1);
	b->len += n;
	return 0;
}

static void usage(FILE *out)
{
	fprintf(out,
		"Usage: hid-typing [options] [TEXT...]\n"
		"\n"
		"Type TEXT (or named keys) on the host through a USB HID gadget\n"
		"keyboard (/dev/hidg0 by default). If no text is given on the\n"
		"command line, stdin is read and typed until EOF.\n"
		"\n"
		"Options:\n"
		"  -d DEV      HID gadget device (default: %s)\n"
		"  -D MS       delay between key press and release in ms (default: %d)\n"
		"  -t TEXT     append TEXT to the text to type\n"
		"  -k KEY      press and release a named key (enter, tab, backspace,\n"
		"              esc, space, up, down, left, right, home, end, delete,\n"
		"              pageup, pagedown, f1..f12, ...); may be repeated\n"
		"  -r          release all keys before typing\n"
		"  -h          show this help\n"
		"\n"
		"Characters use a US keyboard layout on the host.\n",
		DEFAULT_DEV, DEFAULT_DELAY_MS);
}

int main(int argc, char **argv)
{
	const char *dev = DEFAULT_DEV;
	int delay = DEFAULT_DELAY_MS;
	const char *keys[64];
	int nkeys = 0;
	int release = 0;
	int fd, opt, i, rc = 0;
	struct text_buf text = { NULL, 0, 0 };
	int have_cli_text = 0;

	while ((opt = getopt(argc, argv, "d:D:t:k:rh")) != -1) {
		switch (opt) {
		case 'd':
			dev = optarg;
			break;
		case 'D': {
			char *end = NULL;
			long v = strtol(optarg, &end, 10);

			if (!end || *end != '\0' || v < 0 || v > MAX_DELAY_MS) {
				fprintf(stderr, "hid-typing: invalid delay '%s'\n", optarg);
				return 2;
			}
			delay = (int)v;
			break;
		}
		case 't':
			if (buf_append(&text, optarg) < 0)
				goto oom;
			have_cli_text = 1;
			break;
		case 'k':
			if (lookup_named_key(optarg) < 0) {
				fprintf(stderr, "hid-typing: unknown key '%s'\n", optarg);
				return 2;
			}
			if (nkeys >= (int)(sizeof(keys) / sizeof(keys[0]))) {
				fprintf(stderr, "hid-typing: too many -k options\n");
				return 2;
			}
			keys[nkeys++] = optarg;
			break;
		case 'r':
			release = 1;
			break;
		case 'h':
			usage(stdout);
			free(text.data);
			return 0;
		default:
			usage(stderr);
			free(text.data);
			return 2;
		}
	}

	if (optind < argc) {
		for (i = optind; i < argc; i++) {
			if (i > optind && buf_append(&text, " ") < 0)
				goto oom;
			if (buf_append(&text, argv[i]) < 0)
				goto oom;
		}
		have_cli_text = 1;
	}

	fd = open(dev, O_WRONLY);
	if (fd < 0) {
		perror(dev);
		free(text.data);
		return 1;
	}

	if (release && send_report(fd, 0, 0) < 0) {
		perror("hid-typing: release");
		rc = 1;
		goto out;
	}

	for (i = 0; i < nkeys; i++) {
		unsigned char usage = (unsigned char)lookup_named_key(keys[i]);

		if (send_key(fd, 0, usage, delay) < 0) {
			perror("hid-typing: write");
			rc = 1;
			goto out;
		}
	}

	if (have_cli_text) {
		const unsigned char *p = (const unsigned char *)text.data;

		for (; p && *p; p++) {
			unsigned char usage, shift;
			int m = map_char(*p, &usage, &shift);

			if (m == 1)
				continue;
			if (m < 0) {
				fprintf(stderr, "hid-typing: skipping unsupported character 0x%02x\n", *p);
				continue;
			}
			if (send_key(fd, shift ? 0x02 : 0, usage, delay) < 0) {
				perror("hid-typing: write");
				rc = 1;
				goto out;
			}
		}
	} else {
		int c;

		while ((c = getchar()) != EOF) {
			unsigned char usage, shift;
			int m = map_char((unsigned char)c, &usage, &shift);

			if (m == 1)
				continue;
			if (m < 0) {
				fprintf(stderr, "hid-typing: skipping unsupported character 0x%02x\n", c);
				continue;
			}
			if (send_key(fd, shift ? 0x02 : 0, usage, delay) < 0) {
				perror("hid-typing: write");
				rc = 1;
				goto out;
			}
		}
	}

out:
	/* Best effort: never leave a key stuck down on the host. */
	send_report(fd, 0, 0);
	close(fd);
	free(text.data);
	return rc;

oom:
	fprintf(stderr, "hid-typing: out of memory\n");
	free(text.data);
	return 1;
}
