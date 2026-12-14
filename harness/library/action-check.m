#import "LibraryRows.gen.m"
#import "../harness-fail.h"
#import "Shared/FolderPhoto/FolderPhoto.h"

NSNotificationName const SGFolderPhotoChanged = @"SGFolderPhotoChanged";
static UIImage *savedPhoto;
static NSString *savedKey;
NSString *SGL(NSString *key, NSString *english) { return english; }
UIImage *SGFolderPhoto(NSString *key) {
    if (!savedKey) savedKey = [key copy];
    return [savedKey isEqual:key] ? savedPhoto : nil;
}
void SGEditFolderPhoto(UIView *anchor, NSString *key, NSString *title) {}

static __weak UIView *extraArt, *extraCell;
@interface FixtureCovers : NSObject
@end
@implementation FixtureCovers
+ (instancetype)shared { static FixtureCovers *covers; return covers ?: (covers = [self new]); }
- (void)libraryRow:(UIView *)cell artwork:(UIView *)art { extraCell = cell; extraArt = art; }
- (void)forget:(UIView *)owner { extraCell = nil; extraArt = nil; }
@end
@interface _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer : UICollectionViewCell
@end
@implementation _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
@end
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
BOOL SGEnabled(NSString *key) { return YES; }
UIColor *SGRAccentColor(void) { return nil; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return SGFindIdentifier(root, identifier, key); }
static BOOL solid;
BOOL UIAccessibilityIsReduceTransparencyEnabled(void) { return solid; }

int main(void) {
    @autoreleasepool {
        Class covers = objc_allocateClassPair(FixtureCovers.class, "SGRAnimatedCovers", 0);
        HARNESS_CHECK(covers);
        objc_registerClassPair(covers);
        UICollectionViewCell *cell = [[_TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer alloc]
            initWithFrame:CGRectMake(0,0,402,80)];
        cell.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
        UIView *thumb = [[UIView alloc] initWithFrame:CGRectMake(322,8,64,64)];
        UIView *fill = [[UIView alloc] initWithFrame:thumb.bounds];
        fill.backgroundColor = UIColor.redColor;
        [cell.contentView addSubview:row];
        [row addSubview:thumb];
        [thumb addSubview:fill];
        for (NSString *identifier in @[@"AddArtist.Row.Library", @"AddPodcast.Row.Library", @"AddEvent.Row.Library", @"ImportMusic.Row.Library"]) {
            thumb.accessibilityIdentifier = @"Artwork.Row.Library";
            row.accessibilityIdentifier = identifier;
            solid = NO;
            [cell layoutSubviews];
            UIView *pane = thumb.subviews.firstObject;
            HARNESS_CHECK([pane isKindOfClass:UIVisualEffectView.class] && !pane.userInteractionEnabled &&
                          CGColorGetAlpha(fill.backgroundColor.CGColor) == 0);
            HARNESS_CHECK(extraArt == thumb && extraCell == cell);
            CALayer *line = cell.layer.sublayers.lastObject;
            HARNESS_CHECK(!line.hidden && CGRectGetMinX(line.frame) == 0 && CGRectGetMaxX(line.frame) == 310);
            solid = YES;
            [cell layoutSubviews];
            HARNESS_CHECK(!pane.superview);
            pane = thumb.subviews.firstObject;
            HARNESS_CHECK([pane.backgroundColor isEqual:SGRSolidGlassFill()] && pane != fill);
            [cell prepareForReuse];
            HARNESS_CHECK(!pane.superview && [fill.backgroundColor isEqual:UIColor.redColor] && !extraCell);
            row.accessibilityIdentifier = @"Album.Row.Library";
            [cell layoutSubviews];
            HARNESS_CHECK(thumb.subviews.count == 1 && extraArt == thumb);
            row.accessibilityIdentifier = identifier;
            [cell layoutSubviews];
            pane = thumb.subviews.firstObject;
            thumb.accessibilityIdentifier = @"Components.UI.CardLibrary.Artwork";
            [cell layoutSubviews];
            HARNESS_CHECK(!pane.superview && [fill.backgroundColor isEqual:UIColor.redColor] && line.hidden && !extraArt);
        }
        thumb.accessibilityIdentifier = @"Artwork.Row.Library";
        row.accessibilityIdentifier = @"AddArtist.Row.Library";
        [cell layoutSubviews];
        fill.backgroundColor = nil;
        row.accessibilityIdentifier = @"Album.Row.Library";
        [cell layoutSubviews];
        HARNESS_CHECK(thumb.subviews.count == 1 && !fill.backgroundColor && !fill.layer.backgroundColor);
        thumb.accessibilityIdentifier = @"Artwork.Row.Library";
        thumb.bounds = CGRectMake(0,0,48,48);
        [cell layoutSubviews];
        HARNESS_CHECK(thumb.subviews.count == 1 && extraArt == thumb);
        puts("PASS four Add thumbnails, Kit transparency, reuse and reconfiguration, RTL hairline and ExtraCovers");

        row.accessibilityIdentifier = @"Folder.Row.Library";
        thumb.bounds = CGRectMake(0,0,64,64);
        UILabel *title = [UILabel new];
        title.text = @"Focus";
        [row addSubview:title];
        [cell layoutSubviews];
        UIView *button = cell.contentView.subviews.lastObject;
        HARNESS_CHECK([button.accessibilityIdentifier isEqual:@"Spotifix.FolderPhoto"] && savedKey.length);
        HARNESS_CHECK(thumb.subviews.count == 1 && CGRectContainsRect(thumb.frame, button.frame));
        savedPhoto = [UIImage systemImageNamed:@"photo"];
        [NSNotificationCenter.defaultCenter postNotificationName:SGFolderPhotoChanged object:savedKey];
        [cell layoutSubviews];
        UIImageView *overlay = (id)thumb.subviews.lastObject;
        HARNESS_CHECK(overlay.image == savedPhoto && !overlay.userInteractionEnabled);
        [cell layoutSubviews];
        HARNESS_CHECK(thumb.subviews.count == 2 && overlay == thumb.subviews.lastObject);
        title.text = @"Travel";
        [cell layoutSubviews];
        HARNESS_CHECK(!overlay.superview && button.superview);
        title.text = @"Focus";
        row.accessibilityIdentifier = @"Components.UI.CardLibrary";
        thumb.accessibilityIdentifier = @"FolderArtwork.Container";
        [cell layoutSubviews];
        HARNESS_CHECK(overlay.superview == thumb && overlay.image == savedPhoto);
        savedPhoto = nil;
        [cell layoutSubviews];
        HARNESS_CHECK(!overlay.superview && button.superview);
        row.accessibilityIdentifier = @"Playlist.Row.Library";
        thumb.accessibilityIdentifier = @"Artwork.Row.Library";
        [cell layoutSubviews];
        HARNESS_CHECK(!button.superview && !overlay.superview && fill.superview == thumb);
        puts("PASS local folder photo, async refresh, reuse, grid, removal and original artwork");

        // A plain folder can have only the small glyph inside a generic artwork.
        // A playlist with the very same title must never get the photo or pencil.
        row.accessibilityIdentifier = @"Components.UI.RowLibrary";
        thumb.accessibilityIdentifier = @"Components.UI.RowLibrary.Artwork";
        savedPhoto = [UIImage systemImageNamed:@"photo"];
        [cell layoutSubviews];
        HARNESS_CHECK(!button.superview && !overlay.superview);
        UIView *icon = [[UIView alloc] initWithFrame:CGRectMake(17,17,30,30)];
        icon.accessibilityIdentifier = @"Shared.Library.UI.FolderIcon";
        [thumb addSubview:icon];
        [cell layoutSubviews];
        HARNESS_CHECK(button.superview == cell.contentView && overlay.superview == thumb && overlay.image == savedPhoto);
        HARNESS_CHECK(CGRectEqualToRect(overlay.frame, thumb.bounds) && CGRectContainsRect(thumb.frame, button.frame));
        row.accessibilityIdentifier = @"Playlist.Row.Library";
        [cell layoutSubviews];
        HARNESS_CHECK(!button.superview && !overlay.superview);
        row.accessibilityIdentifier = @"Components.UI.RowLibrary";
        icon.hidden = YES;
        [cell layoutSubviews];
        HARNESS_CHECK(!button.superview && !overlay.superview);
        [icon removeFromSuperview];
        row.accessibilityIdentifier = @"Folder.Row.Library";
        [cell layoutSubviews];
        HARNESS_CHECK(button.superview == cell.contentView && overlay.superview == thumb);
        [cell prepareForReuse];
        HARNESS_CHECK(!button.superview && !overlay.superview);
        puts("PASS plain folder glyph, full thumbnail, hidden marker and conflicting playlist reuse");
    }
    return 0;
}
