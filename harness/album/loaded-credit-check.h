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
    // B4: download icon + visible artist must never overlap (relocated badge or Hidden style, LTR & RTL).
    download.hidden = NO;
    drawn = settle();
    HARNESS_CHECK(drawn.image && wrapper.alpha == 1 && e.alpha == 0 && !centered());
    HARNESS_CHECK(!CGRectIntersectsRect([download convertRect:download.bounds toView:row], [artist convertRect:artist.bounds toView:row]));
    e.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    HARNESS_CHECK(!layout() && wrapper.alpha == 1 && title.frame.size.width == original.size.width);
    HARNESS_CHECK(!CGRectIntersectsRect([download convertRect:download.bounds toView:row], [artist convertRect:artist.bounds toView:row]));
    row.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    sub.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    badges.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    artist.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    title.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    HARNESS_CHECK(!layout() && !CGRectIntersectsRect([download convertRect:download.bounds toView:row], [artist convertRect:artist.bounds toView:row]));
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeSpotify);
    e.layer.mask = nil;
    drawn = layout();
    HARNESS_CHECK(drawn.image && !CGRectIntersectsRect([download convertRect:download.bounds toView:row], [artist convertRect:artist.bounds toView:row]));
    row.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    sub.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    badges.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    artist.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    title.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    download.hidden = YES;
    drawn = settle();
    HARNESS_CHECK(drawn.image && fabs(CGRectGetMinX([artist convertRect:artist.bounds toView:row]) - CGRectGetMinX([title convertRect:title.bounds toView:row])) < 1);
    e.layer.mask = [CALayer layer];
    SGSetInt(SGRKeyExplicitBadgeStyle, SGRExplicitBadgeHidden);
    HARNESS_CHECK(!layout() && wrapper.alpha == 1 && e.alpha == 0 && title.frame.size.width == original.size.width);
    HARNESS_CHECK(fabs(CGRectGetMinX([artist convertRect:artist.bounds toView:row]) - CGRectGetMinX([title convertRect:title.bounds toView:row])) < 1);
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
    NSLog(@"[harness] PASS loaded album credit hidden ordinals");
    exit(0);
}
