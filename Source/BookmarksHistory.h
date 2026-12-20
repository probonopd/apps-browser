/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * Bookmarks (nextbsd/nextbsd#916) and History (nextbsd/nextbsd#917).
 *
 * The rest of Browser calls only the hooks below; everything else lives
 * in Bookmarks.m, History.m, BookmarkStar.m, AddressSuggestions.m,
 * LibraryWindow.m and BookmarksHistoryMenus.m.
 *
 *   ~/Library/Browser/Bookmarks.plist   the bookmarks (Bookmarks.h)
 *   ~/Library/Browser/History.db        the pages visited, SQLite (History.h)
 */

#import <AppKit/AppKit.h>

@class WebView;
@class BrowserWindowController;

/* ---- Hooks ---- */

/* main.m: the View, History and Bookmarks menus, and Reopen Closed Tab. */
void BHInstallMenus(NSMenu *mainMenu);

/* BrowserWindowController, once its window is built: the star button, the
   address field's suggestions. */
void BHInstallInWindow(BrowserWindowController *c, NSView *bar,
                       NSTextField *urlField, NSTabView *tabView);

/* BrowserWindowController: the current tab shows `url`, titled `title`. */
void BHWindowDidChangeState(BrowserWindowController *c, NSString *url, NSString *title);

/* BrowserTab: a page was committed (or changed its address in place), and
   a page's title arrived. */
void BHRecordVisit(WebView *view);
void BHRecordTitle(WebView *view, NSString *title);

/* A tab is closing, by itself or with its window: Recently Closed. */
void BHTabWillClose(WebView *view, NSString *title);

/* ---- Shared by the Bookmarks and History files ---- */

/* ~/Library/Browser, made if needed. */
NSString *BHLibraryDirectory(void);
/* The browser window the user was last in, or nil. */
BrowserWindowController *BHFrontController(void);
/* Open `url` in that window's current tab (or a new window). */
void BHOpenURL(NSString *url);
/* The Bookmarks and History window, showing History or the bookmarks. */
void BHShowLibrary(BOOL history);
/* A menu of a bookmarks folder: bookmarks open, folders are submenus. */
NSMenu *BHMenuForFolder(NSDictionary *folder, NSString *title);
/* The Add Bookmark panel (name and folder), a run-loop turn later. */
void BHAddBookmarkTitled(NSString *title, NSString *url, NSWindow *parent);
/* The same for the front window's page. */
void BHAddBookmarkForFrontWindow(void);
/* The Clear History panel. */
void BHRunClearHistoryPanel(NSWindow *parent);
/* Bookmarks › Import Bookmarks…: pick an HTML export and import it. */
void BHRunImportPanel(void);
/* Bookmarks › Export Bookmarks…: the Bookmarks Menu as a Netscape-format
   file, which other browsers import. */
void BHRunExportPanel(void);
/* An address worth keeping in history or bookmarks (http, https, file). */
BOOL BHIsRecordableURL(NSString *url);
/* "github.com/nextbsd" for "https://github.com/nextbsd/": for display. */
NSString *BHShortURL(NSString *url);
