#import "Redesigned/Kit/SGRAccent.h"

#define CREDIT_VIEW(name) @interface name : UIView @end @implementation name @end
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView)
@interface _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView : UIStackView @end
@implementation _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView @end
@interface _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow : UIStackView @end
@implementation _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore7ListRow @end
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge)
CREDIT_VIEW(_TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge)
CREDIT_VIEW(_TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView)
#undef CREDIT_VIEW

// The outer stack has resized the artist slot while the inner stack still has stale frames.
@interface AlbumBadgeStack : UIView
@property (nonatomic, copy) void (^pendingLayout)(void);
@end
@implementation AlbumBadgeStack
- (void)layoutIfNeeded {
    [super layoutIfNeeded];
    void (^layout)(void) = self.pendingLayout;
    self.pendingLayout = nil;
    if (layout) layout();
}
@end

static void checkTruncatedBadge(UICollectionViewCell *cell, UIView *row, UILabel *title, UIView *badge) {
    title.text = @"Sympathy is a knife featuring a very long list of guest artists";
    UIView *owner = title.superview;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.duration = 1;
    [title.layer addAnimation:fade forKey:@"fade"];
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    [title.layer removeAnimationForKey:@"fade"];
    UIImageView *picture = nil;
    for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) picture = (id)v;
    HARNESS_CHECK(picture.image && badge.alpha == 0);
    title.bounds = owner.bounds;
    title.center = CGPointMake(CGRectGetMidX(owner.bounds), CGRectGetMidY(owner.bounds));
    [owner setNeedsLayout];
    [owner layoutIfNeeded];
    CGFloat width = title.bounds.size.width;
    HARNESS_CHECK(title.intrinsicContentSize.width > width);
    CGRect text = [title convertRect:[title textRectForBounds:title.bounds limitedToNumberOfLines:1] toView:row];
    HARNESS_CHECK(fabs(CGRectGetMinX(picture.frame) - CGRectGetMaxX(text) - 4) < 1);
    HARNESS_CHECK(fabs(CGRectGetMidY(picture.frame) - CGRectGetMidY([title convertRect:title.bounds toView:row])) < 1);
    badge.alpha = .6;
    HARNESS_CHECK(badge.alpha == 0);
    [cell layoutIfNeeded];
    HARNESS_CHECK(badge.alpha == 0 && title.bounds.size.width == width);
    [cell prepareForReuse];
    HARNESS_CHECK(fabs(badge.alpha - .6) < .001 && CGRectEqualToRect(title.frame, owner.bounds));
    badge.hidden = YES;
    [cell layoutIfNeeded];
    for (UIView *v in row.subviews) HARNESS_CHECK(![v isKindOfClass:UIImageView.class]);
    HARNESS_CHECK(title.bounds.size.width > width);
}

static void verifyLoadedCredit(UICollectionViewCell *cell) {
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    [cell layoutIfNeeded];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title") removeFromSuperview];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle") removeFromSuperview];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 200, 18), nil);
    UILabel *title = label(top, top.bounds, @"Cry For Me", 13, UIColor.whiteColor, nil);
    CGRect original = title.frame;
    UIView *leading = box(row, UIView.class, CGRectMake(0, 4, 16, 42), nil);
    BOOL (^onTitle)(UIView *) = ^BOOL(UIView *visual) {
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) -
                    CGRectGetMidY([visual convertRect:visual.bounds toView:row])) <= 1;
    };
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 30, 200, 16), nil);
    UIStackView *badges = (id)box(sub, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView.class, CGRectMake(0, 0, 32, 16), nil);
    badges.distribution = UIStackViewDistributionFillEqually;
    UILabel *artist = label(sub, CGRectMake(32, 0, 168, 16), @"The Weeknd", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    UIView *wrapper = artist.superview;
    UIImageView *(^settle)(void) = ^UIImageView *{
        [row layoutIfNeeded];
        [cell.superview layoutIfNeeded];
        for (UIView *v in row.subviews) if ([v isKindOfClass:UIImageView.class]) return (id)v;
        return nil;
    };
    UIImageView *(^layout)(void) = ^UIImageView *{
        [cell setNeedsLayout];
        return settle();
    };
    BOOL (^centered)(void) = ^BOOL{
        return fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) - CGRectGetMidY(row.bounds)) < .5;
    };
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(!SGFlag(SGRKeyAlbumTrackNumbers, NO) && !SGRPlayingBarsEnabled());
    [cell layoutIfNeeded];
    UIView *indicator = box(leading, UIView.class, CGRectMake(0, 7, 12, 12), @"Components.UI.PlayIndicator");
    [cell layoutIfNeeded];
    HARNESS_CHECK(onTitle(indicator));
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    barsToggle(YES);
    HARNESS_CHECK(centered() && onTitle(barsIn(row)));
    barsToggle(NO);
    CGRect slot = CGRectMake(0, 0, 14, 14);
    UIView *age = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class, slot, nil);
    label(age, age.bounds, @"19", 9, UIColor.whiteColor, nil);
    badges.alpha = .3;
    UIImageView *drawn = layout();
    HARNESS_CHECK(drawn.image && fabs(drawn.alpha - .3) < .001 && age.alpha == 0 && wrapper.alpha == 0 && centered());
    HARNESS_CHECK(fabs(drawn.center.y - CGRectGetMidY(row.bounds)) < .5 && title.frame.size.width < original.size.width);
    [age removeFromSuperview];
    UIView *e = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge.class, slot, nil);
    badges.alpha = 1;
    [badges addArrangedSubview:e];
    HARNESS_CHECK(layout().image && e.alpha == 0 && age.alpha == 1);
    UIImageView *download = (id)box(badges, UIImageView.class, slot, @"Components.UI.DownloadIcon");
    download.image = [UIImage systemImageNamed:@"arrow.down.circle"];
    [badges addArrangedSubview:download];
    CGRect (^position)(UIView *) = ^CGRect(UIView *v) { return [v convertRect:v.bounds toView:row]; };
    drawn = settle();
    HARNESS_CHECK(drawn.image && centered() && onTitle(download) && onTitle(drawn));
    HARNESS_CHECK(wrapper.alpha == 0 && sub.alpha == 1 && download.alpha == 1 && e.alpha == 0);
    HARNESS_CHECK(CGRectGetMinX(position(download)) >= CGRectGetMaxX(drawn.frame) + 3);
    CGFloat pairedWidth = title.frame.size.width;
    download.hidden = YES;
    HARNESS_CHECK(settle().image && centered() && CGAffineTransformIsIdentity(download.transform));
    HARNESS_CHECK(title.frame.size.width > pairedWidth);
    download.hidden = NO;
    HARNESS_CHECK(settle().image && centered() && onTitle(download) && title.frame.size.width == pairedWidth);
    // A row without an explicit badge must make room for just the arrow, then the live spinner.
    e.hidden = YES;
    HARNESS_CHECK(!settle() && centered() && onTitle(download) && title.frame.size.width < original.size.width);
    HARNESS_CHECK(CGRectGetMinX(position(download)) >= CGRectGetMinX(position(title)) + ceil(title.intrinsicContentSize.width) + 3);
    download.hidden = YES;
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.center = CGPointMake(8, 8);
    [sub addSubview:spinner];
    [spinner startAnimating];
    HARNESS_CHECK(!layout() && centered() && onTitle(spinner) && spinner.isAnimating);
    [spinner removeFromSuperview];
    HARNESS_CHECK(!layout() && CGAffineTransformIsIdentity(spinner.transform));
    // Some rows put the status beside the subtitle container. Its removal must give the title its width back.
    UIView *status = box(row, UIView.class, CGRectMake(16, 30, 12, 12), @"Components.UI.DownloadBadge");
    HARNESS_CHECK(!settle() && centered() && onTitle(status));
    [status removeFromSuperview];
    [row setNeedsLayout];
    HARNESS_CHECK(!settle() && CGAffineTransformIsIdentity(status.transform));
    download.image = [UIImage systemImageNamed:@"arrow.down.circle.fill"];
    download.hidden = NO;
    sub.clipsToBounds = YES;
    HARNESS_CHECK(!layout() && !centered() && wrapper.alpha == 1 && CGAffineTransformIsIdentity(download.transform));
    sub.clipsToBounds = NO;
    NSString *shortName = title.text;
    title.text = @"A long title with enough words to wrap onto another line";
    title.numberOfLines = 2;
    HARNESS_CHECK(!layout() && !centered() && wrapper.alpha == 1 && CGAffineTransformIsIdentity(download.transform));
    title.numberOfLines = 1;
    HARNESS_CHECK(!layout() && centered() && onTitle(download) && CGRectGetMaxX(position(download)) <= CGRectGetMaxX(position(top)) + .5);
    title.text = shortName;
    title.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    title.textAlignment = NSTextAlignmentRight;
    HARNESS_CHECK(!layout() && centered() && onTitle(download));
    HARNESS_CHECK(CGRectGetMaxX(position(download)) < CGRectGetMaxX(position(title)) - title.intrinsicContentSize.width);
    title.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    title.textAlignment = NSTextAlignmentNatural;
    download.hidden = YES;
    HARNESS_CHECK(!settle() && centered() && title.frame.size.width == original.size.width);
    e.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    UIView *strip = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI34SubtitlePlacementMetadataStripView.class, sub.frame, nil);
    [(UIStackView *)row addArrangedSubview:strip];
    UILabel *metadata = label(strip, strip.bounds, @"Lossless", 10, UIColor.whiteColor, nil);
    HARNESS_CHECK(settle().image && wrapper.alpha == 0 && e.alpha == 0 && !centered() && title.frame.size.width < original.size.width);
    strip.hidden = YES;
    HARNESS_CHECK(settle().image && centered());
    metadata.text = @"  ";
    strip.hidden = NO;
    HARNESS_CHECK(settle().image && centered());
    artist.text = @"The Weeknd, Justice";
    drawn = layout();
    HARNESS_CHECK(drawn.image && wrapper.alpha == 1 && e.alpha == 0 && !centered() && title.frame.size.width < original.size.width);
    HARNESS_CHECK(fabs(CGRectGetMidY(drawn.frame) - CGRectGetMidY([title convertRect:title.bounds toView:row])) < 1);
    HARNESS_CHECK(fabs(CGRectGetMinX([artist convertRect:artist.bounds toView:row]) - CGRectGetMinX([title convertRect:title.bounds toView:row])) < 1);
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform) && onTitle(indicator));
    HARNESS_CHECK([artist.textColor isEqual:[UIColor colorWithWhite:1 alpha:.65]]);
    [cell prepareForReuse];
    [badges removeFromSuperview];
    UIView *group = box(sub, UIView.class, CGRectMake(0, 0, 13, 13), nil);
    AlbumBadgeStack *inner = (id)box(group, AlbumBadgeStack.class, group.bounds, @"Encore.StackView");
    UIView *icon = box(inner, UIView.class, CGRectZero, @"Components.UI.DownloadIcon");
    UIView *explicitBadge = box(inner, e.class, inner.bounds, @"Components.UI.ExplicitIcon");
    for (int downloaded = 1; downloaded >= 0; downloaded--) {
        icon.hidden = !downloaded;
        group.frame = inner.frame = CGRectMake(0, 0, downloaded ? 29 : 13, 13);
        wrapper.frame = CGRectMake(downloaded ? 33 : 17, 0, 120, 13);
        inner.pendingLayout = ^{
            icon.frame = downloaded ? CGRectMake(0, 0, 12, 13) : CGRectZero;
            explicitBadge.frame = CGRectMake(downloaded ? 16 : 0, 0, 13, 13);
        };
        for (int pass = 0; pass < 2; pass++) {
            HARNESS_CHECK(layout().image && explicitBadge.alpha == 0);
            [inner layoutIfNeeded];
            CGRect name = [artist convertRect:artist.bounds toView:row];
            CGRect song = [title convertRect:title.bounds toView:row];
            HARNESS_CHECK(fabs(CGRectGetMinX(name) - CGRectGetMinX(song) - (downloaded ? 16 : 0)) < 1);
        }
        [cell prepareForReuse];
    }
    [group removeFromSuperview];
    [sub addSubview:badges];
    [badges removeArrangedSubview:download];
    [badges insertArrangedSubview:download atIndex:0];
    [(UIStackView *)row removeArrangedSubview:strip];
    strip.translatesAutoresizingMaskIntoConstraints = YES;
    metadata.text = @"Lossless";
    metadata.superview.frame = CGRectMake(0, 0, 40, 16);
    for (int rtl = 0; rtl <= 1; rtl++) {
        for (UIView *view in @[row, sub, badges, artist, title])
            view.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        strip.frame = CGRectMake(rtl ? 16 : 176, 30, 40, 16);
        download.hidden = NO;
        e.hidden = YES;
        badges.frame = CGRectMake(rtl ? 184 : 0, 0, 16, 16);
        wrapper.frame = CGRectMake(rtl ? 60 : 20, 0, 120, 16);
        HARNESS_CHECK(!layout());
        CGRect plainName = [artist convertRect:artist.bounds toView:row];
        [cell prepareForReuse];
        e.hidden = NO;
        badges.frame = CGRectMake(rtl ? 168 : 0, 0, 32, 16);
        wrapper.frame = CGRectMake(rtl ? 44 : 36, 0, 120, 16);
        for (int downloaded = 1; downloaded >= 0; downloaded--) {
            download.hidden = !downloaded;
            for (int hidden = 0; hidden <= 1; hidden++) {
                e.layer.mask = hidden ? [CALayer layer] : nil;
                SGSetInt(SGRKeyExplicitBadgeStyle, hidden ? SGRExplicitBadgeHidden : SGRExplicitBadgeSpotify);
                drawn = layout();
                HARNESS_CHECK(hidden ? !drawn && title.frame.size.width == original.size.width : drawn.image != nil);
                HARNESS_CHECK(wrapper.alpha == 1 && e.alpha == 0 && !centered());
                CGRect name = [artist convertRect:artist.bounds toView:row];
                CGRect info = [metadata convertRect:metadata.bounds toView:row];
                HARNESS_CHECK(!strip.hidden && (rtl ? CGRectGetMaxX(info) <= CGRectGetMinX(name) : CGRectGetMinX(info) >= CGRectGetMaxX(name)));
                if (downloaded) {
                    HARNESS_CHECK(CGRectEqualToRect(name, plainName));
                    CGRect icon = [download convertRect:download.bounds toView:row];
                    CGFloat gap = rtl ? CGRectGetMinX(icon) - CGRectGetMaxX(name) : CGRectGetMinX(name) - CGRectGetMaxX(icon);
                    HARNESS_CHECK(fabs(gap - 4) < 1);
                } else {
                    CGRect song = [title convertRect:title.bounds toView:row];
                    CGFloat delta = rtl ? CGRectGetMaxX(name) - CGRectGetMaxX(song) : CGRectGetMinX(name) - CGRectGetMinX(song);
                    HARNESS_CHECK(fabs(delta) < 1);
                }
                [cell prepareForReuse];
            }
        }
    }
    strip.hidden = YES;
    badges.frame = CGRectMake(0, 0, 32, 16);
    wrapper.frame = CGRectMake(32, 0, 168, 16);
    row.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    sub.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    badges.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    artist.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    title.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = nil;
    artist.text = @"The Weeknd";
    [badges addSubview:age];
    e.layer.mask = [CALayer layer];
    age.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    HARNESS_CHECK(!layout() && wrapper.alpha == 0 && centered() && title.frame.size.width == original.size.width);
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = age.layer.mask = nil;
    drawn = layout();
    HARNESS_CHECK(drawn.image && e.alpha == 0 && age.alpha == 0);
    download.hidden = NO;
    HARNESS_CHECK(settle().image && onTitle(download));
    [cell prepareForReuse];
    HARNESS_CHECK(CGAffineTransformIsIdentity(download.transform));
    HARNESS_CHECK(CGAffineTransformIsIdentity(indicator.transform));
    HARNESS_CHECK(!drawn.superview && wrapper.alpha == 1 && e.alpha == 1 && age.alpha == 1 && CGRectEqualToRect(title.frame, original));
    [age removeFromSuperview];
    artist.text = @"The Weeknd, Justice";
    checkTruncatedBadge(cell, row, title, e);
    NSLog(@"[harness] PASS loaded album credit");
    exit(0);
}

// B5: with track numbers enabled at launch, Hidden badges, and repeated album artist,
// settling the row must leave unchanged child layouts from re-dirtying cell layout.
static void verifyLoadedCreditHiddenOrdinals(UICollectionViewCell *cell) {
    HARNESS_CHECK(SGFlag(SGRKeyAlbumTrackNumbers, NO));
    UIView *row = cell.contentView.subviews.firstObject.subviews.firstObject;
    [cell layoutIfNeeded];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Title") removeFromSuperview];
    [byIdentifier(row, @"EncoreConsumerMobile.View.Granular.Subtitle") removeFromSuperview];
    row.accessibilityIdentifier = @"Components.UI.RetrievalRowElementUI_Loaded";
    UIView *top = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI9TitleView.class, CGRectMake(16, 8, 200, 18), nil);
    UILabel *title = label(top, top.bounds, @"Cry For Me", 13, UIColor.whiteColor, nil);
    UIView *sub = box(row, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI12SubtitleView.class, CGRectMake(16, 30, 200, 16), nil);
    UIStackView *badges = (id)box(sub, _TtCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesView.class, CGRectMake(0, 0, 32, 16), nil);
    badges.distribution = UIStackViewDistributionFillEqually;
    UILabel *artist = label(sub, CGRectMake(32, 0, 168, 16), @"The Weeknd", 11, UIColor.whiteColor, @"RetrievalRowElementUI.Subtitle.Label");
    UIView *wrapper = artist.superview;
    CGRect slot = CGRectMake(0, 0, 14, 14);
    UIView *e = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B13ExplicitBadge.class, slot, nil);
    UIView *age = box(badges, _TtCCC36CreativeWorkPlatform_RetrievalRowKit21RetrievalRowElementUI10BadgesViewP33_9D5FF3EB21C9757CC8B47C2445B48C7B17NineteenPlusBadge.class, slot, nil);
    [badges addArrangedSubview:e];
    [badges addArrangedSubview:age];
    e.layer.mask = [CALayer layer];
    age.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    Class ordinalClass = NSClassFromString(@"SGROrdinal");
    UILabel *(^mountedOrdinal)(void) = ^UILabel *{
        for (UIView *v in row.subviews) if (ordinalClass && [v isKindOfClass:ordinalClass]) return (UILabel *)v;
        return nil;
    };
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while ((!mountedOrdinal() || !mountedOrdinal().text.length) && deadline.timeIntervalSinceNow > 0) {
        [cell setNeedsLayout];
        [row layoutIfNeeded];
        [cell.superview layoutIfNeeded];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    [cell setNeedsLayout];
    [row layoutIfNeeded];
    [cell.superview layoutIfNeeded];
    UILabel *ordinal = mountedOrdinal();
    HARNESS_CHECK(ordinal && ordinal.text.length > 0 && wrapper.alpha == 0);
    HARNESS_CHECK(fabs(CGRectGetMidY([title convertRect:title.bounds toView:row]) - CGRectGetMidY(row.bounds)) < .5);
    HARNESS_CHECK(![cell.layer needsLayout]);
    [row setNeedsLayout];
    [row layoutIfNeeded];
    [sub setNeedsLayout];
    [sub layoutIfNeeded];
    [badges setNeedsLayout];
    [badges layoutIfNeeded];
    HARNESS_CHECK(![cell.layer needsLayout]);
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = age.layer.mask = nil;
    [e removeFromSuperview];
    checkTruncatedBadge(cell, row, title, age);
    NSLog(@"[harness] PASS loaded album credit hidden ordinals");
    exit(0);
}
