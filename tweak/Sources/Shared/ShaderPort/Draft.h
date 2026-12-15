// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#import <Foundation/Foundation.h>

// Returns a self-contained Workshop package; never extracts paths from the archive.
NSData *CloverDraftPackage(NSData *zip, NSString **problem);
