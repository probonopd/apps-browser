/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Browser as the application NSWorkspace opens web links and HTML files
 * with: links clicked in other applications, and pages opened from
 * Workspace. Browser declares it can (BrowserInfo.plist); the user's
 * choice among such applications is kept by NSWorkspace. */
#import <Foundation/Foundation.h>

/* YES when NSWorkspace opens http and https links and HTML files with
 * Browser, chosen by the user or because no other application can. */
BOOL DBIsDefaultBrowser(void);
/* Makes the user's choice Browser for all of them. */
void DBMakeDefaultBrowser(void);
