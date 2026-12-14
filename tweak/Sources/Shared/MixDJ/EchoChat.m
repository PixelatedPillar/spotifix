#import "EchoChat.h"
#import "EchoSpotify.h"
#import "MixDJ.h"
#import "MixDJClaude.h"
#import "Core/SGBrand.h"
#import "Core/SGCore.h"

static UILabel *label(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *view = [UILabel new];
    view.text = text;
    view.textColor = color;
    view.font = [UIFont preferredFontForTextStyle:style];
    view.adjustsFontForContentSizeCategory = YES;
    view.numberOfLines = 0;
    return view;
}

static UIButton *button(NSString *title, NSString *symbol, BOOL filled) {
    UIButtonConfiguration *c = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.tintedButtonConfiguration;
    c.title = title;
    c.image = [UIImage systemImageNamed:symbol];
    c.imagePadding = 8;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseBackgroundColor = filled ? SGBrandUltraviolet() : SGBrandAccentText();
    c.baseForegroundColor = filled ? UIColor.whiteColor : SGBrandAccentText();
    c.titleLineBreakMode = NSLineBreakByWordWrapping;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return b;
}

@interface SGEchoChat : UIViewController <UITextFieldDelegate>
@end

@implementation SGEchoChat {
    SGEchoSpotify *_spotify;
    NSMutableArray<NSString *> *_messages, *_replies;
    NSDictionary *_draft;
    NSArray<NSString *> *_uris;
    NSMutableIndexSet *_selected;
    NSURL *_link;
    UIScrollView *_scroll;
    UIStackView *_body;
    UITextField *_input;
    UIButton *_send;
    UIButton *_action;
    UILabel *_status;
    BOOL _busy;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _spotify = [SGEchoSpotify new];
    _messages = [NSMutableArray array];
    _replies = [NSMutableArray array];
    self.title = SGL(@"settings.echo.chat", @"Ask Echo");
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
        target:self action:@selector(share)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = SGL(@"settings.echo.share_draft", @"Share draft");
    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:_scroll];
    _body = [UIStackView new];
    _body.axis = UILayoutConstraintAxisVertical;
    _body.spacing = 12;
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_body];

    _input = [UITextField new];
    _input.placeholder = SGL(@"settings.echo.prompt", @"Describe a playlist…");
    _input.returnKeyType = UIReturnKeySend;
    _input.enablesReturnKeyAutomatically = YES;
    _input.delegate = self;
    [_input addTarget:self action:@selector(textChanged) forControlEvents:UIControlEventEditingChanged];
    _input.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _input.adjustsFontForContentSizeCategory = YES;
    [_input setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _send = button(nil, @"arrow.up", YES);
    _send.accessibilityLabel = SGL(@"settings.echo.send", @"Send");
    [_send.widthAnchor constraintEqualToConstant:44].active = YES;
    [_send addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *composer = [[UIStackView alloc] initWithArrangedSubviews:@[_input, _send]];
    composer.translatesAutoresizingMaskIntoConstraints = NO;
    composer.layoutMarginsRelativeArrangement = YES;
    composer.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(4, 18, 4, 4);
    composer.spacing = 6;
    composer.layer.cornerRadius = 26;
    composer.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [self.view addSubview:composer];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = _scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [composer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [composer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [composer.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:composer.topAnchor constant:-8],
        [_body.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [_body.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [_body.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [_body.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        [_body.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-40],
    ]];
    [self render:nil];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)share {
    NSMutableArray *lines = [NSMutableArray arrayWithObject:_draft[@"name"]];
    for (NSArray *song in _draft[@"songs"]) [lines addObject:[song componentsJoinedByString:@" — "]];
    [self shareItem:[lines componentsJoinedByString:@"\n"]];
}

- (void)shareItem:(id)item {
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[item] applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)example:(UIButton *)sender {
    _input.text = sender.configuration.title;
    [self textChanged];
    [_input becomeFirstResponder];
}

- (void)textChanged {
    _send.enabled = !_busy && [_input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
}

- (void)setBusy:(BOOL)busy message:(NSString *)message {
    _busy = busy;
    _input.enabled = !busy;
    [self textChanged];
    _status.text = message;
    _status.hidden = !message.length;
    if (busy && message.length) {
        [self.view layoutIfNeeded];
        [_scroll scrollRectToVisible:[_status convertRect:_status.bounds toView:_scroll] animated:NO];
    }
    self.navigationItem.rightBarButtonItem.enabled = _draft && !busy;
    for (UIView *view in _body.arrangedSubviews)
        if ([view isKindOfClass:UIControl.class]) ((UIControl *)view).enabled = !busy;
}

- (void)render:(NSString *)note {
    for (UIView *view in _body.arrangedSubviews) [view removeFromSuperview];
    UILabel *latest = nil;
    if (!_messages.count) {
        [_body addArrangedSubview:label(SGL(@"settings.echo.title", @"What’s the mood?"), UIFontTextStyleLargeTitle, UIColor.labelColor)];
        [_body addArrangedSubview:label(SGL(@"settings.echo.hint", @"Start with an artist or a mood. Ask for changes before saving."), UIFontTextStyleBody, UIColor.secondaryLabelColor)];
        for (NSString *text in @[SGL(@"settings.echo.focus", @"Help me lock in with lots of PinkPantheress"),
                                 SGL(@"settings.echo.drive", @"Late-night R&B for the drive home")]) {
            UIButton *example = button(text, @"music.note", NO);
            [example addTarget:self action:@selector(example:) forControlEvents:UIControlEventTouchUpInside];
            [_body addArrangedSubview:example];
        }
    } else {
        for (NSUInteger i = 0; i < _messages.count; i++) {
            NSString *request = _messages[i];
            UILabel *bubble = label(request, UIFontTextStyleCallout, SGBrandAccentText());
            bubble.textAlignment = NSTextAlignmentRight;
            latest = bubble;
            [_body addArrangedSubview:bubble];
            if (_replies[i].length) [_body addArrangedSubview:label(_replies[i], UIFontTextStyleBody, UIColor.labelColor)];
        }
    }
    NSString *privacy = SGMixDJBrainSetting() == SGMixDJBrainDevice ?
        SGL(@"settings.echo.local", @"Apple Intelligence writes your draft on this iPhone.") :
        SGL(@"settings.echo.privacy", @"Echo uses your DJ brain. With a Claude key, requests and drafts may go to Claude.");
    if (!SGMixDJHasBrain()) privacy = SGL(@"settings.echo.setup", @"Enable Apple Intelligence or add a Claude key in DJ settings to draft a playlist.");
    [_body addArrangedSubview:label(privacy, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
    if (!SGMixDJHasBrain() && SGMixDJBrainSetting() != SGMixDJBrainDevice) {
        UIButton *setup = button(SGL(@"settings.mixdj.claude_key", @"Claude API key"), @"key", NO);
        [setup addTarget:self action:@selector(configureBrain) forControlEvents:UIControlEventTouchUpInside];
        [_body addArrangedSubview:setup];
    }
    _status = label(note, UIFontTextStyleSubheadline, SGBrandAccentText());
    [_body addArrangedSubview:_status];
    if (_draft) {
        [_body addArrangedSubview:label(_draft[@"name"], UIFontTextStyleTitle1, UIColor.labelColor)];
        UIButton *action = _action = button(nil, @"music.note.list", YES);
        [action addTarget:self action:@selector(primary) forControlEvents:UIControlEventTouchUpInside];
        [_body addArrangedSubview:action];
        NSArray *songs = _draft[@"songs"];
        for (NSUInteger index = 0; index < songs.count; index++) {
            NSArray *song = songs[index];
            UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
            c.title = song.lastObject;
            c.subtitle = song.firstObject;
            c.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
            c.baseForegroundColor = UIColor.labelColor;
            c.imagePadding = 12;
            c.contentInsets = NSDirectionalEdgeInsetsMake(5, 0, 5, 0);
            BOOL missing = _uris && !_uris[index].length;
            if (missing) {
                c.subtitle = [NSString stringWithFormat:SGL(@"settings.echo.missing", @"%@ · No match"), song.firstObject];
                c.baseForegroundColor = UIColor.secondaryLabelColor;
            }
            if (_uris) c.image = [UIImage systemImageNamed:missing ? @"minus.circle" :
                ([_selected containsIndex:index] ? @"checkmark.circle.fill" : @"circle")];
            UIButton *row = [UIButton buttonWithConfiguration:c primaryAction:nil];
            row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
            row.tag = (NSInteger)index;
            row.tintColor = SGBrandAccentText();
            if (_uris && !missing && !_link) {
                [row addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
            } else {
                row.userInteractionEnabled = NO;
                row.accessibilityTraits = UIAccessibilityTraitStaticText;
            }
            [_body addArrangedSubview:row];
        }
    }
    [self setBusy:NO message:note];
    [self updateAction];
    [self.view layoutIfNeeded];
    CGFloat y = latest ? CGRectGetMinY(latest.frame) : 0;
    CGFloat limit = MAX(0, _scroll.contentSize.height - _scroll.bounds.size.height);
    [_scroll setContentOffset:CGPointMake(0, MIN(y, limit)) animated:NO];
}

- (void)updateAction {
    UIButton *action = _action;
    if (!action) return;
    UIButtonConfiguration *c = action.configuration;
    if (_link) {
        c.title = SGL(@"settings.echo.share", @"Share playlist link");
        c.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
    } else if (_uris) {
        c.title = [NSString stringWithFormat:SGL(@"settings.echo.save", @"Save privately (%ld)"), (long)_selected.count];
        c.image = [UIImage systemImageNamed:@"lock.fill"];
        action.enabled = _selected.count > 0;
    } else c.title = SGL(@"settings.echo.match", @"Match tracks on Spotify");
    action.configuration = c;
}

- (void)toggle:(UIButton *)row {
    NSUInteger i = row.tag;
    if ([_selected containsIndex:i]) [_selected removeIndex:i];
    else [_selected addIndex:i];
    UIButtonConfiguration *c = row.configuration;
    c.image = [UIImage systemImageNamed:[_selected containsIndex:i] ? @"checkmark.circle.fill" : @"circle"];
    row.configuration = c;
    [self updateAction];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField { [self send]; return NO; }

- (void)configureBrain {
    __weak typeof(self) weakSelf = self;
    SGMixDJAskForKey(^{ [weakSelf render:nil]; });
}

- (void)send {
    NSString *message = [_input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_busy || !message.length) return;
    if (message.length > 320) {
        [self render:SGL(@"settings.echo.long", @"Use up to 320 characters per request.")];
        return;
    }
    [_input resignFirstResponder];
    if (!SGMixDJHasBrain()) {
        [self render:nil];
        [_scroll setContentOffset:CGPointZero animated:NO];
        if (SGMixDJBrainSetting() != SGMixDJBrainDevice) { [self configureBrain]; return; }
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, SGL(@"settings.echo.setup", @"Enable Apple Intelligence or add a Claude key in DJ settings to draft a playlist."));
        return;
    }
    NSMutableArray *history = [_messages mutableCopy];
    [history addObject:message];
    if (history.count > 4) [history removeObjectAtIndex:0];
    [self setBusy:YES message:SGL(@"settings.echo.thinking", @"Putting the tracks in order…")];
    __weak typeof(self) weakSelf = self;
    SGMixDJAskPlaylist(history, _draft, ^(NSDictionary *draft) {
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        if (!draft) {
            [chat render:(SGMixDJBrainSetting() == SGMixDJBrainDevice ? nil : SGMixDJClaudeTryAgain()) ?: SGL(@"settings.echo.failed", @"Echo couldn’t make a list. Try naming an artist or check your DJ brain settings.")];
            return;
        }
        chat->_messages = history;
        [chat->_replies addObject:draft[@"reply"]];
        if (chat->_replies.count > history.count) [chat->_replies removeObjectAtIndex:0];
        chat->_input.text = nil;
        chat->_input.placeholder = SGL(@"settings.echo.refine", @"More like this? Fewer vocals?");
        chat->_draft = draft;
        chat->_uris = nil;
        chat->_link = nil;
        [chat render:nil];
    });
}

- (void)connect {
    NSString *key = @"SGEchoSpotifyClientID";
    NSString *details = [NSString stringWithFormat:SGL(@"settings.echo.client", @"Enter your Spotify developer app’s public client ID. Register %@ as its redirect URI. Matching sends artist and track names to Spotify."), SGEchoSpotify.redirectURI];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.echo.connect", @"Connect Spotify")
        message:details preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.echo.id", @"Client ID");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.text = [NSUserDefaults.standardUserDefaults stringForKey:key];
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.echo.connect", @"Connect Spotify") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        SGEchoChat *chat = weakSelf;
        NSString *client = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!chat || !client.length) return;
        [chat setBusy:YES message:SGL(@"settings.echo.connecting", @"Waiting for Spotify…")];
        [chat->_spotify connect:client window:chat.view.window done:^(BOOL ok) {
            if (!ok) {
                [weakSelf render:SGL(@"settings.echo.login_failed", @"Spotify wasn’t connected. Check the client ID and redirect URI or share the draft instead.")];
                return;
            }
            [NSUserDefaults.standardUserDefaults setObject:client forKey:key];
            SGEchoChat *active = weakSelf;
            if (!active) return;
            // Reconfirm a save after a new login, which may be for a different account.
            if (active->_uris) [active render:SGL(@"settings.echo.review", @"Tap a matched song to include or skip it. Only checked tracks will be saved.")];
            else [active primary];
        }];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSString *)failure:(NSInteger)status {
    if (status == 429) return SGL(@"settings.echo.limit", @"Spotify is limiting requests. Wait a bit and try again.");
    if (status == 403) return SGL(@"settings.echo.denied", @"Check that this account has access to your Spotify developer app.");
    return SGL(@"settings.echo.network", @"Spotify didn’t confirm the request. Check your connection and Library before retrying.");
}

- (void)primary {
    if (_link) { [self shareItem:_link]; return; }
    if (!_spotify.connected) { [self connect]; return; }
    [self.view endEditing:YES];
    __weak typeof(self) weakSelf = self;
    if (!_uris) {
        [self setBusy:YES message:SGL(@"settings.echo.matching", @"Checking Spotify…")];
        NSArray *songs = _draft[@"songs"];
        [_spotify match:songs progress:^(NSUInteger count) {
            [weakSelf setBusy:YES message:[NSString stringWithFormat:SGL(@"settings.echo.progress", @"Checked %ld of %ld"), (long)count, (long)songs.count]];
        } done:^(NSArray<NSString *> *uris, NSInteger status) {
            SGEchoChat *chat = weakSelf;
            if (!chat) return;
            if (!uris) { [chat render:[chat failure:status]]; return; }
            chat->_uris = uris;
            chat->_selected = [[uris indexesOfObjectsPassingTest:^BOOL(NSString *uri, NSUInteger idx, BOOL *stop) {
                return uri.length > 0;
            }] mutableCopy];
            [chat render:chat->_selected.count ? SGL(@"settings.echo.review", @"Tap a matched song to include or skip it. Only checked tracks will be saved.") :
                SGL(@"settings.echo.none", @"No exact matches. Try another draft or share this list.")];
        }];
        return;
    }
    if (!_selected.count) return;
    self.navigationController.modalInPresentation = YES;
    self.navigationItem.leftBarButtonItem.enabled = NO;
    [self setBusy:YES message:SGL(@"settings.echo.saving", @"Saving to your Library…")];
    [_spotify save:_draft[@"name"] uris:[_uris objectsAtIndexes:_selected] done:^(NSURL *link, BOOL added, NSInteger status) {
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        chat.navigationController.modalInPresentation = NO;
        chat.navigationItem.leftBarButtonItem.enabled = YES;
        chat->_link = link;
        NSString *note = added ? SGL(@"settings.echo.saved", @"Saved as a private playlist in your Library.") :
            (link ? SGL(@"settings.echo.partial", @"Playlist created. Spotify didn’t confirm the tracks. Check your Library.") : [chat failure:status]);
        [chat render:note];
    }];
}
@end

void SGShowEchoChat(UIViewController *presenter) {
    if (!presenter || presenter.presentedViewController) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[SGEchoChat new]];
    SGPresentDark(nav);
    nav.view.tintColor = SGBrandAccentText();
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    [presenter presentViewController:nav animated:YES completion:nil];
}
