/*
 * Holds the WM1811 "Voice call" PCM (card 0, device 1: AIF2 <-> modem) open and prepared for
 * the length of a call, so that the codec clocks AIF2 and powers the voice paths. No audio
 * data passes through the application processor. usage: n7100-voice [rate]; ends on SIGTERM,
 * or with status 1 if the PCM can't be opened (n7100-voice.sh then starts it again).
 */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <tinyalsa/asoundlib.h>

static volatile sig_atomic_t stop;
static void on_signal(int sig) { (void)sig; stop = 1; }

static struct pcm *open_pcm(unsigned int flags, struct pcm_config *cfg, const char *name)
{
	struct pcm *pcm = pcm_open(0, 1, flags, cfg);

	if (pcm && pcm_is_ready(pcm))
		return pcm;
	fprintf(stderr, "n7100-voice: %s: %s\n", name, pcm ? pcm_get_error(pcm) : "open");
	return NULL;
}

/* PREPARE is what makes ASoC power the AIF2 paths and unmute; no samples are moved */
static int prepare(struct pcm *pcm, const char *name)
{
	if (!pcm_prepare(pcm))
		return 1;
	fprintf(stderr, "n7100-voice: %s prepare: %s\n", name, pcm_get_error(pcm));
	return 0;
}

int main(int argc, char **argv)
{
	struct pcm_config cfg = {
		.channels = 2, .rate = argc > 1 ? atoi(argv[1]) : 8000,
		/* the link has no DMA behind it (dummy platform): period must be 4096..8192 bytes */
		.period_size = 1024, .period_count = 4, .format = PCM_FORMAT_S16_LE,
	};
	struct pcm *out, *in;
	int out_ok, in_ok, said = 0;

	signal(SIGTERM, on_signal);
	signal(SIGINT, on_signal);
	out = open_pcm(PCM_OUT, &cfg, "playback");
	in = out ? open_pcm(PCM_IN, &cfg, "capture") : NULL;
	if (!in)
		return 1;
	out_ok = prepare(out, "playback");
	in_ok = prepare(in, "capture");
	/*
	 * One direction that fails doesn't take the other one down; it is tried again every
	 * second. sleep(), not pause(): a signal between the check and pause() would be lost.
	 */
	while (!stop) {
		if (out_ok && in_ok && !said) {
			printf("n7100-voice: voice PCM running at %u Hz\n", cfg.rate);
			fflush(stdout);
			said = 1;
		}
		sleep(1);
		if (!stop && !out_ok)
			out_ok = prepare(out, "playback");
		if (!stop && !in_ok)
			in_ok = prepare(in, "capture");
	}
	pcm_close(in);
	pcm_close(out);
	return 0;
}
