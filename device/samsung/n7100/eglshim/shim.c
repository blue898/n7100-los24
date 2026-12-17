/*
 * libEGL_mesa.so shim for the GT-N7100 (Mali-400, lima: OpenGL ES 2.0 only).
 *
 * Chromium's WebView collects its GPU information on an OpenGL ES 3.0 context and does
 * not allow a lower version there. On this driver that fails with EGL_BAD_MATCH, the
 * WebView concludes that it cannot use threaded texture mailboxes and falls back to
 * drawing every page in software into a bitmap (about 20 fps). The context it then
 * works with is created as ES 2.0 without complaint, so the driver is good enough:
 * only the probe fails.
 *
 * This library forwards every EGL entry point to the real Mesa library unchanged. The
 * one exception: in a process that has a Chromium library loaded, a request for an
 * ES 3.x context that the driver refuses with EGL_BAD_MATCH is repeated as ES 2.0.
 * Chromium reads the version of the context it got from GL_VERSION, so it knows it is
 * on ES 2.0. Other processes see exactly the behaviour of the real library.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <link.h>
#include <stdlib.h>
#include <string.h>
#include <android/log.h>

#define TAG "eglshim-n7100"
#define REAL_INSTALLED "/vendor/lib/egl/libEGL_mesa_real.so"
#define REAL_ORIGINAL "/vendor/lib/egl/libEGL_mesa.so"

typedef void *EGLDisplay, *EGLConfig, *EGLContext;
typedef int EGLint;
#define EGL_NONE 0x3038
#define EGL_BAD_MATCH 0x3009
#define EGL_CONTEXT_MAJOR_VERSION 0x3098 /* == EGL_CONTEXT_CLIENT_VERSION */
#define EGL_CONTEXT_MINOR_VERSION 0x30FB
#define MAX_ATTRIBS 64

#define HIDDEN __attribute__((visibility("hidden")))
#define SLOT(name) HIDDEN void *slot_##name;
#include "slots.inc"
#undef SLOT
static EGLContext (*real_create)(EGLDisplay, EGLConfig, EGLContext, const EGLint *);
static EGLint (*real_get_error)(void);

__attribute__((constructor)) static void shim_init(void)
{
	Dl_info me;
	const char *self = dladdr((void *)&shim_init, &me) && me.dli_fname ? me.dli_fname : "";
	void *real = dlopen(REAL_INSTALLED, RTLD_NOW | RTLD_LOCAL);

	/* not installed yet (loaded from a test directory): the driver itself is the real one */
	if (!real && strcmp(self, REAL_ORIGINAL) != 0)
		real = dlopen(REAL_ORIGINAL, RTLD_NOW | RTLD_LOCAL);
	if (!real) {
		__android_log_print(ANDROID_LOG_FATAL, TAG, "cannot load the real EGL library: %s", dlerror());
		abort();
	}
#define SLOT(name) slot_##name = dlsym(real, #name);
#include "slots.inc"
#undef SLOT
	real_create = dlsym(real, "eglCreateContext");
	real_get_error = dlsym(real, "eglGetError");
	if (!real_create || !real_get_error) {
		__android_log_print(ANDROID_LOG_FATAL, TAG, "real EGL library lacks eglCreateContext/eglGetError");
		abort();
	}
}

static int is_chromium_lib(struct dl_phdr_info *info, size_t size, void *data)
{
	const char *n = info->dlpi_name;

	(void)size; (void)data;
	return n && (strstr(n, "libwebviewchromium") || strstr(n, "libmonochrome") ||
		     strstr(n, "libchrome") || strstr(n, "libtrichrome"));
}

static int fallback_wanted(void)
{
	static int yes; /* a Chromium library, once loaded, stays */

	if (!yes) {
		const char *force = getenv("N7100_EGL_ES2_FALLBACK"); /* for testing */

		yes = (force && force[0] == '1') || dl_iterate_phdr(is_chromium_lib, NULL);
	}
	return yes;
}

__attribute__((visibility("default")))
EGLContext eglCreateContext(EGLDisplay dpy, EGLConfig config, EGLContext share, const EGLint *attribs)
{
	EGLint copy[MAX_ATTRIBS + 1];
	int n = 0, major = -1;
	EGLContext ctx;

	if (attribs) {
		for (; attribs[n] != EGL_NONE && n < MAX_ATTRIBS; n += 2)
			if (attribs[n] == EGL_CONTEXT_MAJOR_VERSION)
				major = attribs[n + 1];
	}
	/* anything but "ES 3.x asked for by Chromium" goes through untouched */
	if (major < 3 || n >= MAX_ATTRIBS || !fallback_wanted())
		return real_create(dpy, config, share, attribs);

	ctx = real_create(dpy, config, share, attribs);
	if (ctx)
		return ctx;
	if (real_get_error() != EGL_BAD_MATCH)
		return real_create(dpy, config, share, attribs); /* fails again: restores its error */

	memcpy(copy, attribs, (n + 1) * sizeof(EGLint));
	for (int i = 0; i < n; i += 2) {
		if (copy[i] == EGL_CONTEXT_MAJOR_VERSION)
			copy[i + 1] = 2;
		else if (copy[i] == EGL_CONTEXT_MINOR_VERSION)
			copy[i + 1] = 0;
	}
	ctx = real_create(dpy, config, share, copy);
	__android_log_print(ANDROID_LOG_INFO, TAG, "ES %d.x context refused, ES 2.0 instead: %s",
			    major, ctx ? "ok" : "failed too");
	return ctx;
}
