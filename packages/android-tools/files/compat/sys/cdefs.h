/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Minimal <sys/cdefs.h> for building android-tools' adbd against musl.
 *
 * musl does not ship this header, but the 2013 android-tools sources include
 * it from qemu_pipe.h, base64.c, services.c, cutils/bitops.h and
 * libcutils/android_reboot.c. They only use the __BEGIN_DECLS/__END_DECLS
 * markers from it; everything else they need comes straight from the
 * compiler and the C library headers.
 *
 * This directory is force-included with -I from the package Makefile, so it
 * is only visible while building this package.
 */
#ifndef _MSM89XX_COMPAT_SYS_CDEFS_H
#define _MSM89XX_COMPAT_SYS_CDEFS_H

#ifndef __BEGIN_DECLS
#define __BEGIN_DECLS
#endif

#ifndef __END_DECLS
#define __END_DECLS
#endif

#endif
