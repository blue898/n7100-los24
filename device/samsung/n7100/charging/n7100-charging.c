/*
 * Watches for the charger to stop because the battery is too cold or too hot (kernel patches
 * 0163-0166), and to go on. Each time it runs
 *	<command> cold|hot <temperature in 0.1 degrees C, may be empty> show|update
 *	<command> none "" clear
 * which has to return 0 when that has been dealt with. Sleeps until the kernel reports a change of
 * a power supply; only while charging is paused it looks at the temperature once in a minute.
 * usage: n7100-charging <command>
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/netlink.h>
#include <poll.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

#define BATTERY "/sys/class/power_supply/max170xx_battery/"
#define WAKE_LOCK "n7100-charging"
/* exists while there's a notification: so that a restart of this program doesn't forget it */
#define SHOWN "/dev/n7100-charging.shown"
#define UPDATE_MS 60000		/* while charging is paused */
#define UPDATE_TEMP 10		/* 0.1 degrees C */
#define RETRY_MS 10000
#define TRIES 3

extern char **environ;

enum reason { NONE, COLD, HOT };
static const char *const names[] = { "none", "cold", "hot" };

struct state {
	enum reason reason;
	char temp[16];		/* empty: not known */
};

static int read_file(const char *path, char *buf, size_t size)
{
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	ssize_t n;

	buf[0] = 0;
	if (fd < 0)
		return 0;
	n = read(fd, buf, size - 1);
	close(fd);
	if (n <= 0)
		return 0;
	buf[n] = 0;
	buf[strcspn(buf, "\n")] = 0;
	return 1;
}

static void write_file(const char *path, const char *text)
{
	int fd = open(path, O_WRONLY | O_CLOEXEC);

	if (fd < 0)
		return;
	if (write(fd, text, strlen(text)) < 0)
		fprintf(stderr, "n7100-charging: %s: %s\n", path, strerror(errno));
	close(fd);
}

static struct state read_state(void)
{
	struct state s = { NONE, "" };
	char buf[32];

	/* 4: on hold to protect the battery; its health says what's wrong with it */
	if (!read_file(BATTERY "charging_state", buf, sizeof(buf)) || strcmp(buf, "4"))
		return s;
	read_file(BATTERY "health", buf, sizeof(buf));
	if (!strcmp(buf, "Cold"))
		s.reason = COLD;
	else if (!strcmp(buf, "Overheat"))
		s.reason = HOT;
	else
		return s;
	read_file(BATTERY "temp", s.temp, sizeof(s.temp));
	return s;
}

static int run(const char *command, const struct state *s, const char *what)
{
	char *args[] = { (char *)command, (char *)names[s->reason], (char *)s->temp, (char *)what, NULL };
	int status = -1;
	pid_t pid;

	/* Don't fall asleep half-way. It has a time limit (ns), in case this program gets killed. */
	write_file("/sys/power/wake_lock", WAKE_LOCK " 60000000000");
	if (!posix_spawn(&pid, command, NULL, NULL, args, environ))
		while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
			;
	write_file("/sys/power/wake_unlock", WAKE_LOCK);
	return status == 0;
}

/* Waits for a change of a power supply, but not longer than that (-1: no limit) */
static void wait_for_change(int fd, int ms)
{
	struct pollfd p = { .fd = fd, .events = POLLIN };
	char buf[4096];
	int found = 0;

	while (poll(&p, 1, found ? 0 : ms) > 0) {
		ssize_t n = recv(fd, buf, sizeof(buf) - 1, MSG_DONTWAIT);

		if (n < 0) {
			/* ENOBUFS: some got lost */
			found |= errno == ENOBUFS;
			if (errno != ENOBUFS && errno != EAGAIN && errno != EINTR)
				exit(1);
			continue;
		}
		buf[n] = 0;
		for (char *s = buf; s < buf + n; s += strlen(s) + 1)
			found |= !strcmp(s, "SUBSYSTEM=power_supply");
	}
}

int main(int argc, char **argv)
{
	struct sockaddr_nl addr = { .nl_family = AF_NETLINK, .nl_groups = 1 };
	struct state shown = { NONE, "" };
	int fd, tries = 0;

	if (argc != 2)
		return 1;
	fd = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_KOBJECT_UEVENT);
	if (fd < 0 || bind(fd, (struct sockaddr *)&addr, sizeof(addr))) {
		fprintf(stderr, "n7100-charging: uevents: %s\n", strerror(errno));
		return 1;
	}
	if (!access(SHOWN, F_OK))
		shown.reason = access(BATTERY, F_OK) ? NONE : COLD;	/* or HOT, it gets shown anew */

	for (int start = 1;; start = 0) {
		struct state now = read_state();
		const char *what = NULL;
		int ms = now.reason ? UPDATE_MS : -1;

		if (now.reason != shown.reason || (start && now.reason))
			what = now.reason ? "show" : "clear";
		else if (now.reason && now.temp[0] &&
			 (!shown.temp[0] || abs(atoi(now.temp) - atoi(shown.temp)) >= UPDATE_TEMP))
			what = "update";

		if (what) {
			int fd2 = now.reason ? open(SHOWN, O_WRONLY | O_CREAT | O_CLOEXEC, 0600) : -1;

			if (fd2 >= 0)
				close(fd2);
			if (run(argv[1], &now, what) || ++tries == TRIES) {
				if (tries == TRIES)
					fprintf(stderr, "n7100-charging: %s %s failed\n",
						what, names[now.reason]);
				tries = 0;
				shown = now;
				if (!now.reason)
					unlink(SHOWN);
				continue;	/* what has happened meanwhile? */
			}
			ms = RETRY_MS;
		}
		wait_for_change(fd, ms);
	}
}
