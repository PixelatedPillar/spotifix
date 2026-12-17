#import "Core/SGCore.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/AlbumQueue/AlbumQueueNotice.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/SongMenu.h"

@interface SGLikedTracks : NSObject
+ (id)playlistModel:(id)controller;
+ (id)renderedTrackIn:(UIView *)content;
+ (id)legacyTrackIn:(UIView *)view;
+ (NSURL *)artistTrackIn:(id)binder row:(NSInteger)row;
@end

@protocol SGLikedPlaylistModel <NSObject>
- (NSURL *)playlistURL;
- (NSString *)formatListType;
@end
@interface SPTLikedSongsPlaylistValidator : NSObject
+ (BOOL)isLikedSongsPlaylistWithUrl:(NSURL *)url formatListType:(NSString *)type;
@end

static BOOL likedPlaylist(UIViewController *controller) {
    id<SGLikedPlaylistModel> model = [SGLikedTracks playlistModel:controller];
    if (![model respondsToSelector:@selector(playlistURL)] || ![model respondsToSelector:@selector(formatListType)]) return NO;
    NSURL *url = model.playlistURL;
    Class validator = NSClassFromString(@"SPTLikedSongsPlaylistValidator");
    return url && [validator respondsToSelector:@selector(isLikedSongsPlaylistWithUrl:formatListType:)] &&
        [validator isLikedSongsPlaylistWithUrl:url formatListType:model.formatListType];
}

static NSString *trackURI(UIScrollView *list, UIView *cell) {
    NSString *uri;
    if ([list isKindOfClass:UITableView.class]) {
        UITableView *table = (id)list;
        NSIndexPath *path = [table indexPathForCell:(id)cell];
        // CollectionArtistTableViewBinder renders model.tracks in section zero, then albums.
        if (!path || path.section != 0) return nil;
        uri = [SGLikedTracks artistTrackIn:table.dataSource row:path.row].absoluteString;
    } else {
        if (![cell.accessibilityIdentifier isEqualToString:@"Playlist.ItemCell"]) return nil;
        static char selectableKey, menuKey;
        id track = [SGLikedTracks renderedTrackIn:((UICollectionViewCell *)cell).contentView];
        if (!track) {
            UIView *content = SGFindRemembered(cell, &selectableKey, ^BOOL(UIView *view) {
                return SGClassEndsWith(view.class, @"SelectableContentView");
            });
            if (content) track = [SGLikedTracks legacyTrackIn:content];
        }
        if (track == NSNull.null) return nil;
        if (track) uri = [track absoluteString];
        else {
            UIView *menu = SGFindIdentifier(cell, SGAlbumQueueButtonPrefix, &menuKey);
            NSString *identifier = [menu.accessibilityIdentifier substringFromIndex:SGAlbumQueueButtonPrefix.length];
            if (identifier.length) uri = [@"spotify:track:" stringByAppendingString:identifier];
        }
    }
    uri = SGSongMenuCanonicalURI(uri);
    return SGSpotifyValidURI(uri, @"track") ? uri : nil;
}

static char pageKey, selectionKey, markKey, titleKey, listKey;

@interface SGLikedMark : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, strong) UIImageView *indicator;
@end

@implementation SGLikedMark
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.isAccessibilityElement = YES;
    _indicator = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"circle"]
                                  highlightedImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _indicator.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    _indicator.clipsToBounds = YES;
    [self addSubview:_indicator];
    self.selected = NO;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = 26, margin = 16;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _indicator.frame = CGRectMake(rtl ? margin : self.bounds.size.width - side - margin,
                                  (self.bounds.size.height - side) / 2, side, side);
    _indicator.layer.cornerRadius = side / 2;
}
- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    _indicator.highlighted = selected;
    _indicator.tintColor = selected ? UIColor.systemGreenColor : UIColor.whiteColor;
    self.backgroundColor = selected ? [UIColor.systemGreenColor colorWithAlphaComponent:0.14] : UIColor.clearColor;
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
}
@end

@interface SGLikedSelection : NSObject
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic, weak) UIScrollView *list;
@property (nonatomic, weak) UINavigationItem *navigation;
@property (nonatomic, strong) UIBarButtonItem *selectButton, *cancelButton, *actions;
@property (nonatomic) BOOL supplementsBack;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *selected;
@property (nonatomic, strong) NSHashTable<SGLikedMark *> *marks;
- (void)refresh;
- (void)install;
- (void)uninstall;
@end

@implementation SGLikedSelection
- (void)showButtons:(NSArray<UIBarButtonItem *> *)buttons {
    UINavigationItem *item = self.navigation;
    NSMutableArray *left = [NSMutableArray array];
    for (UIBarButtonItem *existing in item.leftBarButtonItems) {
        if (existing != self.selectButton && existing != self.cancelButton && existing != self.actions)
            [left addObject:existing];
    }
    BOOL supplement = self.supplementsBack || (buttons.count && !left.count);
    if (item.leftItemsSupplementBackButton != supplement) item.leftItemsSupplementBackButton = supplement;
    [left addObjectsFromArray:buttons];
    if (![left isEqualToArray:item.leftBarButtonItems]) item.leftBarButtonItems = left.count ? left : nil;
}

- (void)install {
    if (!self.selectButton) {
        self.supplementsBack = self.navigation.leftItemsSupplementBackButton;
        self.selectButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle"]
                                                             style:UIBarButtonItemStylePlain target:self action:@selector(begin)];
        self.selectButton.accessibilityLabel = SGL(@"settings.pixie.library.select", @"Select");
    }
    [self showButtons:self.selected ? @[self.cancelButton, self.actions] : @[self.selectButton]];
}

- (void)updateCount {
    self.actions.title = [NSString stringWithFormat:@"%lu ▾", (unsigned long)self.selected.count];
    self.actions.enabled = self.selected.count > 0;
    self.actions.accessibilityLabel = [NSString stringWithFormat:SGL(@"liked.selected", @"Selected: %lu"), (unsigned long)self.selected.count];
}

- (void)begin {
    self.selected = [NSMutableOrderedSet orderedSet];
    self.marks = [NSHashTable weakObjectsHashTable];
    self.cancelButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(cancel)];
    __weak typeof(self) weakSelf = self;
    UIAction *playlist = [UIAction actionWithTitle:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
        image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) { [weakSelf addToPlaylist]; }];
    UIAction *queue = [UIAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
        image:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) { [weakSelf addToQueue]; }];
    UIAction *remove = [UIAction actionWithTitle:SGL(@"liked.remove", @"Remove from Liked Songs")
        image:[UIImage systemImageNamed:@"heart.slash"] identifier:nil handler:^(UIAction *action) { [weakSelf confirmRemoval]; }];
    remove.attributes = UIMenuElementAttributesDestructive;
    self.actions = [[UIBarButtonItem alloc] initWithTitle:nil menu:[UIMenu menuWithChildren:@[playlist, queue, remove]]];
    [self updateCount];
    objc_setAssociatedObject(self.list, &selectionKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self install];
    [self refresh];
}

- (void)end {
    objc_setAssociatedObject(self.list, &selectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGLikedMark *mark in self.marks.allObjects) {
        objc_setAssociatedObject(mark.superview, &markKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [mark removeFromSuperview];
    }
    self.marks = nil;
    self.selected = nil;
}
- (void)cancel {
    [self end];
    [self install];
}
- (void)uninstall {
    [self end];
    [self showButtons:@[]];
}

- (void)refresh {
    UIScrollView *list = self.list;
    NSArray *cells;
    if ([list isKindOfClass:UITableView.class]) cells = [(UITableView *)list visibleCells];
    else cells = [(UICollectionView *)list visibleCells];
    for (UIView *cell in cells) {
        SGLikedMark *mark = objc_getAssociatedObject(cell, &markKey);
        NSString *uri = trackURI(list, cell);
        if (!uri) {
            if (mark) mark.hidden = YES;
            continue;
        }
        if (!mark) {
            mark = [[SGLikedMark alloc] initWithFrame:cell.bounds];
            [mark addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
            [self.marks addObject:mark];
            objc_setAssociatedObject(cell, &markKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [cell addSubview:mark];
        }
        mark.hidden = NO;
        if (![mark.uri isEqualToString:uri]) {
            mark.uri = uri;
            UIView *title = SGFindIdentifier(cell, @"Track.Row.Content.Title", &titleKey);
            mark.accessibilityLabel = title.accessibilityLabel ?: cell.accessibilityLabel ?: self.selectButton.accessibilityLabel;
        }
        BOOL selected = [self.selected containsObject:uri];
        if (mark.selected != selected) mark.selected = selected;
    }
}

- (void)toggle:(SGLikedMark *)mark {
    if (![mark.uri isEqualToString:trackURI(self.list, mark.superview)]) { [self refresh]; return; }
    if (mark.selected) [self.selected removeObject:mark.uri];
    else [self.selected addObject:mark.uri];
    [self refresh];
    [self updateCount];
}

- (void)failed {
    [SGAlbumQueueNotice showIn:self.page.viewIfLoaded.window title:SGL(@"liked.failed", @"Couldn’t update the selected songs.")
                       detail:nil symbol:@"exclamationmark.circle"];
}

- (void)addToPlaylist {
    NSURLComponents *components = [NSURLComponents componentsWithString:@"spotify:add-to-playlist"];
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"entities" value:[self.selected.array componentsJoinedByString:@","]]];
    if (SGOpenSpotifyURI(components.URL)) [self cancel];
    else [self failed];
}

- (void)addToQueue {
    UIWindow *window = self.page.viewIfLoaded.window;
    NSArray *tracks = self.selected.array;
    [self cancel];
    SGQueueTrackURIs(tracks, ^(BOOL queued) {
        NSString *message = queued ? SGL(@"settings.album.queue.added", @"Added to Queue") :
            SGL(@"liked.queue_failed", @"Couldn’t confirm the selection was queued. Check the queue before trying again.");
        [SGAlbumQueueNotice showIn:window title:message detail:nil symbol:queued ? @"text.line.last.and.arrowtriangle.forward" : @"exclamationmark.circle"];
    });
}

- (void)confirmRemoval {
    NSString *title = [NSString stringWithFormat:SGL(@"liked.confirm", @"Remove from Liked Songs? (%lu)"), (unsigned long)self.selected.count];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *uri in self.selected) [urls addObject:[NSURL URLWithString:uri]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (SGRemoveLikedTracks(urls, ^(BOOL removed) {
            if (!removed) dispatch_async(dispatch_get_main_queue(), ^{ [self failed]; });
        })) [self cancel];
        else [self failed];
    }]];
    SGPresentDark(alert);
    [self.page presentViewController:alert animated:YES completion:nil];
}
@end

static void attach(UIViewController *page, BOOL artist) {
    SGLikedSelection *selection = objc_getAssociatedObject(page, &pageKey);
    if (!selection) {
        UINavigationItem *item = page.navigationController.navigationBar.topItem;
        if (!item || (!artist && !likedPlaylist(page))) return;
        UIScrollView *list = (id)SGFindIdentifier(page.viewIfLoaded, artist ? @"CollectionArtistView.tableView" : @"SPTFreeTierPlaylistTableView", &listKey);
        if (![list isKindOfClass:artist ? UITableView.class : UICollectionView.class]) return;
        selection = [SGLikedSelection new];
        selection.page = page;
        selection.list = list;
        selection.navigation = item;
        objc_setAssociatedObject(page, &pageKey, selection, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [selection install];
}

static void detach(UIViewController *page) {
    [objc_getAssociatedObject(page, &pageKey) uninstall];
    objc_setAssociatedObject(page, &pageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, NO);
}
- (void)viewDidDisappear:(BOOL)animated {
    detach((id)self);
    %orig;
}
%end

%hook _TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    attach((id)self, YES);
}
- (void)viewDidDisappear:(BOOL)animated {
    detach((id)self);
    %orig;
}
%end

%group LikedPlaylist
%hook SGLikedPlaylistList
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end
%end

%group LikedLegacyPlaylist
%hook SGLikedLegacyPlaylistList
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end
%end

%hook SPTTableView
- (void)layoutSubviews {
    %orig;
    [(SGLikedSelection *)objc_getAssociatedObject(self, &selectionKey) refresh];
}
%end

%ctor {
    Class list = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25FTPPlaylistCollectionView");
    Class legacy = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView");
    if (list) {
        %init(LikedPlaylist, SGLikedPlaylistList = list);
    }
    if (legacy && legacy != list) {
        %init(LikedLegacyPlaylist, SGLikedLegacyPlaylistList = legacy);
    }
    if (!list && !legacy) SGLog(@"liked songs: no compatible playlist collection view");
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController",
                       @"_TtC27CollectionArtist_ArtistImpl30CollectionArtistViewController",
                       @"SPTLikedSongsPlaylistValidator", @"SPTTableView"]);
}
