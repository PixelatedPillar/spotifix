// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#pragma once

#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/ShaderPort/SGPortHost.h"
#import <objc/runtime.h>

BOOL ShaderHostHook(Class cls, SEL selector, IMP replacement, IMP *previous);
id ShaderHostObject(id object, const char *name);
NSInteger ShaderHostInteger(id object, const char *name, NSInteger fallback);
CGFloat ShaderHostFloat(id object, const char *name, CGFloat fallback);
BOOL ShaderHostBool(id object, const char *name);
void ShaderHostInstallPlayer(void);
void ShaderHostInstallLyrics(void);
void ShaderHostInstallLockScreen(void);
BOOL ShaderHostIsFullLyrics(UIView *page);
