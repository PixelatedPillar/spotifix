// Search redesign: before iOS 26 put the full screen search field and its buttons on glass.
// Focus uses the same dark surface for Browse and the active field on all supported versions.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRFocus.h"

static NSString *const kBrowseFieldIdentifier = @"SearchHeaderFind.SearchBar";
static NSString *const kFieldClassName = @"_TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button8Tertiary";
// What Navbar/SearchField.x takes for the field: only a field it made a capsule of is covered.
static const CGFloat kFieldMinWidth = 200, kFieldMinHeight = 40, kFieldMaxHeight = 60;

static char kFocusPlateKey;

static void roundBox(UIView *view) {
    CALayer *layer = view.layer;
    if (layer.cornerRadius != SGRRadiusCover) layer.cornerRadius = SGRRadiusCover;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

// The Focus layout's field on the Browse page. Navbar/SearchField.x restyles the field on each of its layout passes,
// when it moves to a window and when Spotify builds its content again, and none of that is undone here. A solid plate
// of the field's own goes in over the glass pane and under everything Spotify draws: a capsule lies inside a rounded
// box of its size, so the plate covers the pane whole whenever that file brings it back. This pass, which follows
// that file's (the %ctor below), then hides the pane and takes the capsule's radius off the button. The text and the
// glyph stay white, as that file holds them; a press still moves the field as it does the capsule.
static void flattenBrowseField(UIView *button) {
    if (![button.accessibilityIdentifier isEqualToString:kBrowseFieldIdentifier]) return;
    CGSize size = button.bounds.size;
    if (size.width < kFieldMinWidth || size.height < kFieldMinHeight || size.height > kFieldMaxHeight) return;

    UIView *plate = objc_getAssociatedObject(button, &kFocusPlateKey);
    if (!plate) {
        plate = [UIView new];
        plate.userInteractionEnabled = NO;
        plate.accessibilityElementsHidden = YES;
        plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        // A step lighter than the black page (SGRAmoled.x), and lighter than the grays it turns black.
        plate.backgroundColor = SGRElevated(UIColor.blackColor);
        roundBox(plate);
        objc_setAssociatedObject(button, &kFocusPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSArray<UIView *> *subviews = button.subviews;
    UIView *pane = nil;
    for (UIView *sub in subviews) {
        if (sub != plate && SGIsGlassSurface(sub)) pane = sub;
    }
    NSUInteger wanted = pane ? [subviews indexOfObjectIdenticalTo:pane] + 1 : 0;
    if (plate.superview != button) {
        [button insertSubview:plate atIndex:wanted];
    } else if ([subviews indexOfObjectIdenticalTo:plate] != wanted) {
        if (pane) [button insertSubview:plate aboveSubview:pane];
        else [button sendSubviewToBack:plate];
    }
    if (!CGRectEqualToRect(plate.frame, button.bounds)) plate.frame = button.bounds;
    SGHideGlassFrom(button, 0);
    roundBox(button);

    static BOOL logged;
    if (!logged && button.window) {
        logged = YES;
        SGLog(@"redesign search: the Browse field flat at %@, the Focus layout, its glass pane %@",
              NSStringFromCGSize(size), pane ? @"hidden" : @"not found");
    }
}

// On iOS 26 the material is Spotify's. Remove only background effects the size of
// the control, keeping the text view, selection, keyboard and clear button intact.
static void focusFieldSurface(UIView *control, UIView *input) {
    if (control.bounds.size.height < 20 || [control isKindOfClass:UIVisualEffectView.class]) return;
    roundBox(control);
    UIColor *surface = SGRElevated(UIColor.blackColor);
    if (![control.backgroundColor isEqual:surface]) control.backgroundColor = surface;
    for (UIView *child in control.subviews) {
        if (child == input || [input isDescendantOfView:child]) continue;
        if (child.bounds.size.width < control.bounds.size.width - 3 || child.bounds.size.height < 20) continue;
        if (![child isKindOfClass:UIVisualEffectView.class] && !SGClassNamed(child.class, @"LiquidGlass")) continue;
        // Some Reprise versions draw the glass as a sibling, others wrap an effect view.
        if (SGFirstView(child, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] || [v isKindOfClass:UITextView.class];
        })) continue;
        if (!child.hidden) child.hidden = YES;
    }
}

static void focusActiveField(UIView *container) {
    static char inputKey;
    UIView *input = SGRFindByIdentifier(container, @"SearchBarSearch.TextField", &inputKey);
    UIView *fill = nil;
    // Prefer the field's actual backing over the nested text-editing wrappers.
    for (UIView *v = input.superview; v && v != container; v = v.superview) {
        if (v.bounds.size.width < 100 || v.bounds.size.height < 20 || [v isKindOfClass:UIStackView.class]) continue;
        if ([v isKindOfClass:UIVisualEffectView.class] || [v.superview isKindOfClass:UIVisualEffectView.class]) continue;
        if (v.bounds.size.width >= container.bounds.size.width - 2 && !v.layer.cornerRadius) continue;
        fill = v;
        if (v.layer.cornerRadius > 0) break;
    }
    if (!fill) {
        for (UIView *wrapper in container.subviews) {
            for (UIView *candidate in wrapper.subviews) {
                if (candidate.bounds.size.width < 100 || candidate.layer.cornerRadius <= 0) continue;
                if (input && ![input isDescendantOfView:candidate]) continue;
                fill = candidate;
                break;
            }
            if (fill) break;
        }
    }
    if (!fill) return;
    focusFieldSurface(fill, input);
    for (UIView *sibling in fill.superview.subviews) {
        if (sibling == fill || CGRectIntersectsRect(sibling.frame, fill.frame)) continue;
        if ([sibling isKindOfClass:UIButton.class] || [sibling.accessibilityIdentifier containsString:@"Cancel"]) {
            focusFieldSurface(sibling, nil);
        }
    }
}

static void dressField(UIView *container) {
    if (!container.window) return;
    if (SGRFocus()) {
        focusActiveField(container);
        return;
    }
    for (UIView *wrapper in container.subviews) {
        for (UIView *fill in wrapper.subviews) {
            if (![fill isMemberOfClass:UIView.class] || fill.bounds.size.width < 100 || fill.layer.cornerRadius <= 0) continue;
            SGRGlassFlatBox(fill, YES);
            SGForEachView(wrapper, ^(UIView *other) {
                if (![other isDescendantOfView:fill] && [other isKindOfClass:UIButton.class]) SGRGlassFlatBox(other, YES);
            });
            return;
        }
    }
}

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGRFocus()) {
        // Once every %ctor has run, so this pass wraps Navbar/SearchField.x's hooks on the class and runs after them
        // whatever order the two files were linked in. The class is shared app-wide; the pass leaves by the identifier.
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRPassView(NSClassFromString(kFieldClassName), ^(UIView *button) { flattenBrowseField(button); });
        });
    }
    if (!SGRFocus() && !SGBelowiOS26()) return;
    SGRPassController(NSClassFromString(@"_TtC18Search_FeatureImpl20HeaderViewController"), ^(UIViewController *page) {
        static char field;
        UIView *root = page.viewIfLoaded;
        if (!root.window) return;
        root.opaque = NO;
        root.backgroundColor = UIColor.clearColor;
        dressField(SGRFindByIdentifier(root, @"SearchBarSearch", &field));
    });
    const char *name = "_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer";
    Class bar = SGRFocus() ? SGFileprivateViewClass(name, UIView.class) : NSClassFromString(@(name));
    SGRPassView(bar, ^(UIView *v) {
        if ([v.accessibilityIdentifier isEqual:@"SearchBarSearch"]) dressField(v);
    });
}
