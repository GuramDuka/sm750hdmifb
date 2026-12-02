// SPDX-License-Identifier: GPL-2.0-only
/*
 * sm750-mouse - inject synthetic relative pointer motion through /dev/uinput.
 *
 * Purpose: drive the SM750 driver with a known pointer workload so the
 * per-frame cost can be measured without a human moving a real mouse.
 *
 * The device declares relative axes only.  There is deliberately no key,
 * button, absolute or LED capability and no code path that could emit one:
 * this helper cannot type and cannot click.  It moves the pointer and nothing
 * else.
 *
 * The uinput device is destroyed and the node closed on normal completion and
 * on SIGINT/SIGTERM/SIGQUIT, so no virtual input device is left behind.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <glob.h>
#include <limits.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#define DEVICE_NAME "sm750 probe pointer"
#define EVENTS_PER_STEP 3
#define STARTUP_SETTLE_NS 300000000L

enum exit_code {
	EXIT_OK = 0,
	EXIT_USAGE = 2,
	EXIT_OPEN = 3,
	EXIT_IOCTL = 4,
};

static volatile sig_atomic_t stop_requested;
static unsigned long steps_emitted;
static int uinput_fd = -1;

static void usage(void)
{
	fprintf(stderr,
		"usage: sm750-mouse [--seconds N] [--rate HZ] "
		"[--pattern circle|sweep|jitter]\n");
}

static void on_signal(int sig)
{
	(void)sig;
	stop_requested = 1;
}

static int parse_number(const char *text, long *out)
{
	char *end = NULL;
	long value;

	errno = 0;
	value = strtol(text, &end, 10);
	if (errno != 0 || end == text || !end || *end != '\0')
		return -1;
	*out = value;
	return 0;
}

static int parse_args(int argc, char **argv, long *seconds, long *rate,
		      const char **pattern)
{
	static const struct option options[] = {
		{ "seconds", required_argument, NULL, 's' },
		{ "rate", required_argument, NULL, 'r' },
		{ "pattern", required_argument, NULL, 'p' },
		{ NULL, 0, NULL, 0 },
	};
	int option;

	while ((option = getopt_long(argc, argv, "", options, NULL)) != -1) {
		switch (option) {
		case 's':
			if (parse_number(optarg, seconds) != 0)
				return -1;
			break;
		case 'r':
			if (parse_number(optarg, rate) != 0)
				return -1;
			break;
		case 'p':
			if (strcmp(optarg, "circle") != 0 &&
			    strcmp(optarg, "sweep") != 0 &&
			    strcmp(optarg, "jitter") != 0)
				return -1;
			*pattern = optarg;
			break;
		default:
			return -1;
		}
	}
	if (optind != argc)
		return -1;
	return 0;
}

static int setup_device(void)
{
	struct uinput_setup setup;

	if (ioctl(uinput_fd, UI_SET_EVBIT, EV_REL) < 0)
		return -1;
	if (ioctl(uinput_fd, UI_SET_EVBIT, EV_SYN) < 0)
		return -1;
	if (ioctl(uinput_fd, UI_SET_RELBIT, REL_X) < 0)
		return -1;
	if (ioctl(uinput_fd, UI_SET_RELBIT, REL_Y) < 0)
		return -1;

	memset(&setup, 0, sizeof(setup));
	setup.id.bustype = BUS_USB;
	setup.id.vendor = 0x1d6b;
	setup.id.product = 0x0104;
	setup.id.version = 1;
	snprintf(setup.name, sizeof(setup.name), "%s", DEVICE_NAME);

	if (ioctl(uinput_fd, UI_DEV_SETUP, &setup) < 0)
		return -1;
	if (ioctl(uinput_fd, UI_DEV_CREATE) < 0)
		return -1;
	return 0;
}

static void report_device_node(void)
{
	glob_t matches;

	memset(&matches, 0, sizeof(matches));
	if (glob("/sys/class/input/event*/device/name", 0, NULL, &matches) != 0)
		return;

	for (size_t index = 0; index < matches.gl_pathc; index++) {
		char name[UINPUT_MAX_NAME_SIZE];
		char node[PATH_MAX];
		char *slash;
		FILE *file;

		file = fopen(matches.gl_pathv[index], "r");
		if (!file)
			continue;
		if (!fgets(name, sizeof(name), file)) {
			fclose(file);
			continue;
		}
		fclose(file);
		name[strcspn(name, "\r\n")] = '\0';
		if (strcmp(name, DEVICE_NAME) != 0)
			continue;

		snprintf(node, sizeof(node), "%s", matches.gl_pathv[index]);
		slash = strrchr(node, '/');
		if (slash)
			*slash = '\0';
		slash = strrchr(node, '/');
		if (slash)
			*slash = '\0';
		slash = strrchr(node, '/');
		printf("virtual pointer: /dev/input/%s\n", slash ? slash + 1 : node);
		break;
	}
	globfree(&matches);
}

static void step_for_pattern(const char *pattern, unsigned long step,
			     int *dx, int *dy)
{
	static const int ring[8][2] = {
		{ 6, 0 }, { 4, 4 }, { 0, 6 }, { -4, 4 },
		{ -6, 0 }, { -4, -4 }, { 0, -6 }, { 4, -4 },
	};

	if (strcmp(pattern, "circle") == 0) {
		*dx = ring[step % 8][0];
		*dy = ring[step % 8][1];
	} else if (strcmp(pattern, "sweep") == 0) {
		*dx = (step % 40) < 20 ? 6 : -6;
		*dy = 0;
	} else {
		*dx = (step % 2) ? -3 : 3;
		*dy = (step % 2) ? 2 : -2;
	}
}

static void cleanup(void)
{
	if (uinput_fd >= 0) {
		ioctl(uinput_fd, UI_DEV_DESTROY);
		close(uinput_fd);
		uinput_fd = -1;
	}
	printf("virtual pointer removed after %lu events\n", steps_emitted);
}

int main(int argc, char **argv)
{
	long seconds = 30;
	long rate = 120;
	const char *pattern = "circle";
	struct timespec startup = { 0, STARTUP_SETTLE_NS };
	struct timespec delay;
	unsigned long total;
	unsigned long step;

	if (parse_args(argc, argv, &seconds, &rate, &pattern) != 0) {
		usage();
		return EXIT_USAGE;
	}

	if (seconds < 1)
		seconds = 1;
	else if (seconds > 300)
		seconds = 300;
	if (rate < 1)
		rate = 1;
	else if (rate > 250)
		rate = 250;

	uinput_fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
	if (uinput_fd < 0) {
		if (errno == EACCES)
			fprintf(stderr,
				"sm750-mouse: /dev/uinput is not writable; "
				"run as root or grant the ACL\n");
		else if (errno == ENOENT)
			fprintf(stderr,
				"sm750-mouse: /dev/uinput does not exist; "
				"load the uinput module\n");
		else
			fprintf(stderr, "sm750-mouse: cannot open /dev/uinput: %s\n",
				strerror(errno));
		return EXIT_OPEN;
	}

	if (setup_device() != 0) {
		fprintf(stderr, "sm750-mouse: cannot configure uinput: %s\n",
			strerror(errno));
		close(uinput_fd);
		uinput_fd = -1;
		return EXIT_IOCTL;
	}

	signal(SIGINT, on_signal);
	signal(SIGTERM, on_signal);
	signal(SIGQUIT, on_signal);

	nanosleep(&startup, NULL);
	report_device_node();

	total = (unsigned long)seconds * (unsigned long)rate;
	delay.tv_sec = 0;
	delay.tv_nsec = 1000000000L / rate;

	for (step = 0; step < total && !stop_requested; step++) {
		struct input_event events[EVENTS_PER_STEP];
		int dx;
		int dy;

		step_for_pattern(pattern, step, &dx, &dy);
		memset(events, 0, sizeof(events));
		events[0].type = EV_REL;
		events[0].code = REL_X;
		events[0].value = dx;
		events[1].type = EV_REL;
		events[1].code = REL_Y;
		events[1].value = dy;
		events[2].type = EV_SYN;
		events[2].code = SYN_REPORT;
		events[2].value = 0;

		if (write(uinput_fd, events, sizeof(events)) !=
		    (ssize_t)sizeof(events)) {
			fprintf(stderr, "sm750-mouse: cannot emit motion: %s\n",
				strerror(errno));
			cleanup();
			return EXIT_IOCTL;
		}
		steps_emitted++;
		nanosleep(&delay, NULL);
	}

	cleanup();
	return EXIT_OK;
}
