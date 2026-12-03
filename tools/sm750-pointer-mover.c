// SPDX-License-Identifier: GPL-2.0-only
/*
 * sm750-pointer-mover - deterministic uinput relative-pointer sweep.
 *
 * Purpose: drive the SM750 driver with a fixed, repeatable pointer schedule so
 * the per-pointer-step copy cost can be measured (the staged-copy criterion:
 * at most 64 rows and 16384 bytes per pointer step).  Unlike tools/sm750-mouse
 * this mover emits a fixed 1 px / 40 ms schedule instead of a configurable
 * rate, so two runs are byte-identical in their event stream.
 *
 * Scope: one uinput device with EV_REL REL_X/REL_Y and EV_SYN only.  No key,
 * button, absolute or LED capability is declared and no code path can emit
 * one, so this program can move the pointer and nothing else.
 *
 * Sweep (default): 200 single-step moves of 1 px right, 40 ms apart, then a
 * 10 px travel emitted as ten back-to-back 1 px events, then the device is
 * destroyed.  Total travel 210 px right.  --smoke emits two events (REL_X 1
 * and SYN_REPORT) and exits, for the create/destroy check.
 *
 * The device name is "sm750 probe pointer" on purpose: the installed udev
 * rule /etc/udev/rules.d/99-sm750-probe-pointer.rules matches that name and
 * sets ENV{ID_INPUT_MOUSE}=1 plus ENV{ID_SEAT}=seat0, without which libinput
 * classifies the node as generic input and ignores it.
 *
 * Needs: /dev/uinput is mode 0600 root:root on this host (not writable by
 * coder, which is not in the input group), so this binary needs a root run.
 * The allowlisted helper /usr/local/sbin/sm750-mouse runs its own binary and
 * cannot run this one.  The measurement is owner-supervised: once the udev
 * rule is in place the live pointer moves.  This tool is not wired into
 * `make check`.
 *
 * Usage: sm750-pointer-mover [--smoke]
 *
 * Exit codes: 0 ok, 2 bad usage, 3 /dev/uinput could not be opened,
 * 4 a uinput ioctl failed, 5 an event write failed.
 *
 * Provenance: written during the SM750 Mesa gallium work (T5 arm A); recovered
 * from scratch on 2026-12-03, scratch path /mega/tmp/sm750/t5/pointer-mover.c.
 */

#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define DEVICE_NAME "sm750 probe pointer"
#define STEPS 200
#define STEP_NS 40000000L
#define TRAVEL 10

static int uinput_fd = -1;
static unsigned long events_emitted;

static void usage(void)
{
	fprintf(stderr, "usage: sm750-pointer-mover [--smoke]\n");
}

static void destroy(void)
{
	if (uinput_fd >= 0) {
		ioctl(uinput_fd, UI_DEV_DESTROY);
		close(uinput_fd);
		uinput_fd = -1;
	}
	printf("sm750-pointer-mover: device destroyed after %lu events\n",
	       events_emitted);
}

static int emit(int dx, int dy)
{
	struct input_event ev[3];

	memset(ev, 0, sizeof(ev));
	ev[0].type = EV_REL;
	ev[0].code = REL_X;
	ev[0].value = dx;
	ev[1].type = EV_REL;
	ev[1].code = REL_Y;
	ev[1].value = dy;
	ev[2].type = EV_SYN;
	ev[2].code = SYN_REPORT;
	ev[2].value = 0;

	if (write(uinput_fd, ev, sizeof(ev)) != (ssize_t)sizeof(ev)) {
		fprintf(stderr, "sm750-pointer-mover: cannot emit motion: %s\n",
			strerror(errno));
		return -1;
	}
	events_emitted++;
	return 0;
}

static int setup(void)
{
	struct uinput_setup usetup;

	uinput_fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
	if (uinput_fd < 0) {
		fprintf(stderr,
			"sm750-pointer-mover: cannot open /dev/uinput: %s%s\n",
			strerror(errno),
			errno == EACCES ?
			" (mode 0600 root:root; coder is not in group input)" :
			"");
		return 3;
	}

	if (ioctl(uinput_fd, UI_SET_EVBIT, EV_REL) < 0 ||
	    ioctl(uinput_fd, UI_SET_EVBIT, EV_SYN) < 0 ||
	    ioctl(uinput_fd, UI_SET_RELBIT, REL_X) < 0 ||
	    ioctl(uinput_fd, UI_SET_RELBIT, REL_Y) < 0) {
		fprintf(stderr, "sm750-pointer-mover: UI_SET_*BIT: %s\n",
			strerror(errno));
		return 4;
	}

	memset(&usetup, 0, sizeof(usetup));
	usetup.id.bustype = BUS_VIRTUAL;
	usetup.id.vendor = 0x0001;
	usetup.id.product = 0x0001;
	snprintf(usetup.name, UINPUT_MAX_NAME_SIZE, "%s", DEVICE_NAME);
	if (ioctl(uinput_fd, UI_DEV_SETUP, &usetup) < 0) {
		fprintf(stderr, "sm750-pointer-mover: UI_DEV_SETUP: %s\n",
			strerror(errno));
		return 4;
	}
	if (ioctl(uinput_fd, UI_DEV_CREATE) < 0) {
		fprintf(stderr, "sm750-pointer-mover: UI_DEV_CREATE: %s\n",
			strerror(errno));
		return 4;
	}
	printf("sm750-pointer-mover: device created, name \"%s\"\n",
	       DEVICE_NAME);
	return 0;
}

int main(int argc, char **argv)
{
	struct timespec delay = { 0, STEP_NS };
	struct timespec startup = { 0, 150000000L };
	int smoke = 0;
	int rc;
	int i;

	if (argc > 2) {
		usage();
		return 2;
	}
	if (argc == 2) {
		if (strcmp(argv[1], "--smoke") != 0) {
			usage();
			return 2;
		}
		smoke = 1;
	}

	rc = setup();
	if (rc != 0) {
		destroy();
		return rc;
	}

	/* Let udev and libinput see the node before the first event. */
	nanosleep(&startup, NULL);

	if (smoke) {
		if (emit(1, 0) != 0) {
			destroy();
			return 5;
		}
		destroy();
		return 0;
	}

	for (i = 0; i < STEPS; i++) {
		if (emit(1, 0) != 0) {
			destroy();
			return 5;
		}
		nanosleep(&delay, NULL);
	}
	for (i = 0; i < TRAVEL; i++) {
		if (emit(1, 0) != 0) {
			destroy();
			return 5;
		}
	}

	destroy();
	return 0;
}
