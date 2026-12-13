/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The toolbar's symbols, drawn rather than shipped as images, so they stay
 * sharp at any scale factor and in the toolbar's ink. */
#import <AppKit/AppKit.h>

typedef enum {
    BGBack,
    BGForward,
    BGReload,
    BGStop,
    BGPlus
} BGGlyph;

/* The symbol, side points square; made once per glyph and side. */
NSImage *BGGlyphImage(BGGlyph glyph, CGFloat side);
