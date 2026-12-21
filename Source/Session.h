/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The windows and tabs from last time: kept while Browser runs, so they
 * survive a crash too, and reopened at launch unless turned off in
 * Preferences. */
#import <Foundation/Foundation.h>

BOOL BSRestoresSession(void);
void BSSetRestoresSession(BOOL restore);

/* Something a session holds changed (a tab, its page, a window): keep it,
 * soon, once for many changes. */
void BSSessionDidChange(void);
/* Browser quits or its last window closes: keep the session as it is now
 * and nothing that closes after. */
void BSSessionWillEnd(void);
/* Opens the windows and tabs from last time; NO when there were none. */
BOOL BSRestoreSession(void);
