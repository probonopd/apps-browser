/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 *
 * Bookmarks (nextbsd/nextbsd#916), in ~/Library/Browser/Bookmarks.plist:
 *
 *   { Version = 1;
 *     BookmarksMenu = { Title = "Bookmarks Menu"; Children = ( item, ... ); }; }
 *
 * An item is a bookmark, { Title; URL; }, or a folder, { Title; Children; }.
 * Items are mutable dictionaries, compared by identity.
 */

#import <Foundation/Foundation.h>

/* Posted when the bookmarks change. */
extern NSString *const BHBookmarksDidChangeNotification;

extern NSString *const BHTitle;
extern NSString *const BHURL;
extern NSString *const BHChildren;

BOOL BHIsFolder(NSDictionary *item);

@interface BHBookmarks : NSObject
{
    NSMutableDictionary *_root;
    NSMutableSet        *_urls;   /* every bookmarked address */
}

+ (BHBookmarks *)sharedBookmarks;

- (NSMutableDictionary *)menu;

/* Every folder, the Bookmarks Menu first, as
   { Folder = folder; Depth = NSNumber; }. */
- (NSArray *)allFolders;
- (NSMutableDictionary *)parentOfItem:(NSDictionary *)item;
- (BOOL)isItem:(NSDictionary *)item insideFolder:(NSDictionary *)folder;
- (BOOL)hasBookmarkForURL:(NSString *)url;
/* Bookmarks whose title or address has `text`. */
- (NSArray *)bookmarksMatching:(NSString *)text;

- (NSMutableDictionary *)addBookmarkTitled:(NSString *)title URL:(NSString *)url
                                  toFolder:(NSMutableDictionary *)folder;
- (NSMutableDictionary *)addFolderTitled:(NSString *)title
                                toFolder:(NSMutableDictionary *)folder;
- (void)setTitle:(NSString *)title ofItem:(NSMutableDictionary *)item;
- (void)removeItems:(NSArray *)items;
/* Move `item` into `folder` at `index` (NSNotFound: at the end). */
- (BOOL)moveItem:(NSMutableDictionary *)item toFolder:(NSMutableDictionary *)folder
         atIndex:(NSUInteger)index;

/* Import a Netscape-format bookmarks file (what Safari, Firefox and
   Chrome export) into a new folder at the end of the Bookmarks Menu.
   Returns the number of bookmarks, or 0 and a reason. */
- (NSUInteger)importHTMLFile:(NSString *)path folderTitle:(NSString **)folderTitle
                       error:(NSString **)why;
/* The Bookmarks Menu as a Netscape-format bookmarks file, which other
   browsers import. NO and a reason when it cannot be written. */
- (BOOL)exportHTMLFile:(NSString *)path error:(NSString **)why;
@end
