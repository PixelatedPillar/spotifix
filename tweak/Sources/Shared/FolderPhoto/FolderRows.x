// The same library cell hosts the root, nested folders and grid cards in both layouts.
// Never change Spotify's image, item model or menu. Add an uninteractive photo and one edit control.
#import "Core/SGCore.h"
#import "Shared/FolderPhoto/FolderPhoto.h"

static char kBinding, kFolder;

static UICollectionView *collectionFor(UIView *cell) {
    for (UIView *v = cell.superview; v; v = v.superview)
        if ([v isKindOfClass:UICollectionView.class]) return (id)v;
    return nil;
}

static NSString *folderURI(id value) {
    NSString *s = [value isKindOfClass:NSURL.class] ? [value absoluteString] :
                  [value isKindOfClass:NSString.class] ? value : nil;
    if (![s hasPrefix:@"spotify:"] || [s hasSuffix:@":"]) return nil;
    return [s hasPrefix:@"spotify:folder:"] || ([s hasPrefix:@"spotify:user:"] && [s containsString:@":folder:"]) ? s : nil;
}

static NSString *modelURI(UICollectionViewCell *cell) {
    UICollectionView *list = collectionFor(cell);
    id source = list.dataSource;
    if (![source isKindOfClass:UICollectionViewDiffableDataSource.class]) return nil;
    NSIndexPath *path = [list indexPathForCell:cell];
    if (!path) return nil;
    id item = [(UICollectionViewDiffableDataSource *)source itemIdentifierForIndexPath:path];
    NSString *uri = folderURI(item);
    if (uri) return uri;
    for (NSString *name in @[@"folderURI", @"URI", @"uri"]) {
        SEL getter = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(object_getClass(item), getter);
        if (!method || method_getNumberOfArguments(method) != 2) continue;
        char result[2] = {0};
        method_getReturnType(method, result, sizeof(result));
        if (result[0] != '@') continue;
        uri = folderURI(((id (*)(id, SEL))method_getImplementation(method))(item, getter));
        if (uri) return uri;
    }
    return nil;
}

static NSString *firstTitle(UIView *view, UIView *art) {
    UILabel *label = (id)SGFirstView(view, ^BOOL(UIView *v) {
        return [v isKindOfClass:UILabel.class] && !v.hidden && (!art || ![v isDescendantOfView:art]) && ((UILabel *)v).text.length;
    });
    return [label.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// Some versions use opaque diffable identifiers. Scope the fallback to the parent folder, never a
// row index, playlist count or collage that changes when the user sorts or adds music.
static NSString *localKey(UICollectionViewCell *cell, NSString *title) {
    NSString *uri = modelURI(cell);
    if (uri.length) return uri;
    if (!title.length) return nil;
    NSString *parent = @"";
    for (UIView *v = cell.superview; v; v = v.superview) {
        if (!SGClassNamed(v.class, @"YourLibrary_FolderImpl") || !SGClassEndsWith(v.class, @"FolderView")) continue;
        UIView *heading = SGFirstView(v, ^BOOL(UIView *child) {
            return [child.accessibilityIdentifier isEqual:@"YourLibraryFolderHeader.title"];
        });
        parent = firstTitle(heading, nil) ?: heading.accessibilityLabel;
        if (!parent.length) return nil;
        break;
    }
    return [NSString stringWithFormat:@"name:%lu:%@%@", (unsigned long)parent.length, parent, title];
}

@interface SGFolderPhotoButton : UIButton
@property (nonatomic, weak) UICollectionViewCell *cell;
@property (nonatomic, weak) UIView *art;
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *folderTitle;
@end

static void bindFolder(UICollectionViewCell *cell);

@implementation SGFolderPhotoButton
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _photo = [UIImageView new];
    _photo.clipsToBounds = YES;
    _photo.contentMode = UIViewContentModeScaleAspectFill;
    _photo.accessibilityElementsHidden = YES;
    _photo.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
    config = [config configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithPaletteColors:
        @[UIColor.whiteColor, [UIColor colorWithWhite:0.08 alpha:0.9]]]];
    [self setImage:[UIImage systemImageNamed:@"pencil.circle.fill" withConfiguration:config] forState:UIControlStateNormal];
    self.tintColor = UIColor.whiteColor;
    self.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    self.contentVerticalAlignment = UIControlContentVerticalAlignmentBottom;
    self.accessibilityIdentifier = @"Spotifix.FolderPhoto";
    self.accessibilityLabel = SGL(@"folderphoto.title", @"Folder photo");
    self.accessibilityHint = SGL(@"folderphoto.local", @"Only on this device. Folder photos don’t sync with Spotify.");
    [self addTarget:self action:@selector(edit) forControlEvents:UIControlEventTouchUpInside];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:SGFolderPhotoChanged object:nil];
    return self;
}
- (void)changed:(NSNotification *)note {
    if ([self.key isEqual:note.object]) [self.cell setNeedsLayout];
}
- (void)edit {
    NSString *original = self.key;
    if (!self.cell || !original) return;
    bindFolder(self.cell);
    if (self.window && [self.key isEqual:original]) SGEditFolderPhoto(self, original, self.folderTitle);
}
- (void)detach {
    [self.photo removeFromSuperview];
    self.photo.image = nil;
    self.art = nil;
    self.key = nil;
    self.folderTitle = nil;
    [self removeFromSuperview];
}
@end

static void bindFolder(UICollectionViewCell *cell) {
    SGFolderPhotoButton *button = objc_getAssociatedObject(cell, &kBinding);
    UIView *folder = SGFindRemembered(cell.contentView, &kFolder, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        return [identifier isEqual:@"Folder.Row.Library"] || [identifier isEqual:@"FolderArtwork.Container"] ||
               SGClassNamed(v.class, @"FolderArtworkView");
    });
    if (!folder) {
        if (button.superview) [button detach];
        return;
    }
    BOOL row = [folder.accessibilityIdentifier isEqual:@"Folder.Row.Library"];
    UIView *art = row ? SGFirstView(folder, ^BOOL(UIView *v) {
        return [v.accessibilityIdentifier isEqual:@"Artwork.Row.Library"] ||
               [v.accessibilityIdentifier isEqual:@"FolderArtwork.Container"] || SGClassNamed(v.class, @"FolderArtworkView");
    }) : folder;
    CGRect frame = art ? [art convertRect:art.bounds toView:cell.contentView] : CGRectZero;
    CGFloat side = MIN(frame.size.width, frame.size.height);
    if (side < 40 || !SGShownUnder(art, cell)) { [button detach]; return; }
    NSString *title = firstTitle(row ? folder : cell.contentView, art);
    NSString *key = localKey(cell, title);
    if (!key) { [button detach]; return; }
    if (!button) {
        button = [[SGFolderPhotoButton alloc] initWithFrame:CGRectZero];
        button.cell = cell;
        objc_setAssociatedObject(cell, &kBinding, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.art != art) {
        [button.photo removeFromSuperview];
        button.art = art;
    }
    if (![button.key isEqual:key]) button.key = key;
    if (![button.folderTitle isEqual:title]) {
        button.folderTitle = title;
        button.accessibilityValue = title;
    }
    UIImage *image = SGFolderPhoto(key);
    UIImageView *photo = button.photo;
    if (photo.image != image) photo.image = image;
    if (image) {
        photo.frame = art.bounds;
        photo.layer.cornerRadius = art.layer.cornerRadius;
        photo.layer.cornerCurve = art.layer.cornerCurve;
        if (photo.superview != art) [art addSubview:photo];
        else if (art.subviews.lastObject != photo) [art bringSubviewToFront:photo];
    } else if (photo.superview) [photo removeFromSuperview];
    // Leave most of the thumbnail, and the whole text area, to the open-folder gesture.
    CGFloat hit = MIN(44, floor(side * 0.56));
    BOOL rtl = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect target = CGRectMake(rtl ? CGRectGetMinX(frame) : CGRectGetMaxX(frame) - hit,
                               CGRectGetMaxY(frame) - hit, hit, hit);
    if (!CGRectEqualToRect(button.frame, target)) button.frame = target;
    if (button.superview != cell.contentView) [cell.contentView addSubview:button];
    else if (cell.contentView.subviews.lastObject != button) [cell.contentView bringSubviewToFront:button];
}

%hook _TtC21YourLibrary_CommonKit47YourLibrarySwipeableCollectionViewCellContainer
- (void)layoutSubviews {
    %orig;
    if ([(id)self isKindOfClass:UICollectionViewCell.class]) bindFolder((UICollectionViewCell *)self);
}
- (void)prepareForReuse {
    [(SGFolderPhotoButton *)objc_getAssociatedObject(self, &kBinding) detach];
    %orig;
}
%end

%ctor {
    %init;
}
