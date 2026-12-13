// Mod Settings > DJ (App/ModSettings.x links it, under either look): the switch, the vibe (in the DJ's sheet), the
// note as a pick starts, Claude's key, model and transitions, and the log.
#import "Core/SGGlass.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPlaybackHeader.h"
#import "Settings/SGPageStyle.h"
#import "MixDJ.h"
#import "MixDJVoice.h"
#import "MixDJEleven.h"
#import "MixDJBadge.h"
#import "MixDJClaude.h"
#import "MixDJTaste.h"
#import "Shared/AutoMix/SGAutoMixPairs.h"

UIViewController *SGMixDJSettingsPage(void) {
    __block __weak SGModPage *weakPage;
    // Two rows' notes say what was last read: the credits row the month, the forecast and any problem; the brain row why
    // Apple Intelligence can't answer; Claude's key and model rows why Claude is on hold (SGMixDJClaudeProblem). Set again
    // before each reload.
    __block __weak SGModRow *weakCredits, *weakBrain, *weakKey, *weakModel, *weakLearned;
    NSString *creditsNote = @"Used today, of today's limit. As credits run low the DJ keeps its lines shorter. Tap to check again.";
    NSString *brainNote = @"Who picks each song and names each vibe's DJ.";
    NSString *keyNote = @"Optional. Claude can choose with the DJ, plan sets, write lines and make vibes. The DJ does all of it on "
                        @"its own without one.";
    NSString *modelNote = @"Opus and Sonnet plan sets; Haiku picks song by song.";
    void (^noteRows)(void) = ^{
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:creditsNote];
        if (SGMixDJElevenCredits()) [parts addObject:SGMixDJElevenCredits()];
        if (SGMixDJElevenForecast()) [parts addObject:[SGMixDJElevenForecast() stringByAppendingString:@"."]];
        if (SGMixDJElevenProblem()) [parts addObject:[SGMixDJElevenProblem() stringByAppendingString:@"."]];
        weakCredits.subtitle = [parts componentsJoinedByString:@"\n"];
        weakLearned.subtitle = SGMixDJTasteLearned();
        NSString *unavailable = SGMixDJBrainSetting() == SGMixDJBrainClaude ? nil : SGMixDJOnDeviceUnavailable();
        weakBrain.subtitle = unavailable ? [NSString stringWithFormat:@"%@\n%@.", brainNote, unavailable] : brainNote;
        // Claude on hold (out of credits, the key not accepted, busy), and what the DJ does meanwhile: said once, under the
        // key, or under the model when it is the model the key may not use.
        NSString *problem = SGMixDJHasKey() ? SGMixDJClaudeProblem() : nil;
        NSString *held = problem ? [problem stringByAppendingString:@". Until then the DJ carries on with its own picks, sets and lines."] : nil;
        BOOL onModel = held && SGMixDJClaudeModelHold();
        weakKey.subtitle = held && !onModel ? [NSString stringWithFormat:@"%@\n%@", keyNote, held] : keyNote;
        weakModel.subtitle = onModel ? [NSString stringWithFormat:@"%@\n%@", modelNote, held] : modelNote;
    };
    // The model row shows only with a key, so a key added or removed asks the rows again.
    void (^reload)(void) = ^{
        noteRows();
        [weakPage refreshVisibility];
        [weakPage.tableView reloadData];
    };

    SGPlaybackHeader *header = [[SGPlaybackHeader alloc] initWithTitle:SGL(@"menu.dj", @"DJ")
        detail:SGL(@"settings.mixdj.intro", @"Pick a vibe or let the DJ follow the song you’re playing.")
        mark:^UIImage *(BOOL on, CGFloat height) { return SGMixDJBall(on, height); }
        enabled:^BOOL { return SGMixDJOn(); }];
    __weak SGPlaybackHeader *weakHeader = header;
    SGModRow *toggle = SGOptionRow(SGL(@"menu.dj", @"DJ"), nil, SGKeyMixDJ);
    toggle.changed = ^(BOOL on) { SGMixDJSetOn(on); [header refresh]; };
    // The DJ's disco ball, as on its row in Mod Settings (App/ModSettings.x) and on the player (MixDJBadge.h); the
    // hexagon-grid ball is the nearest symbol, for wherever the row shows without its tile. The DJ's own rows sit on
    // Spotifix's ultraviolet (Core/SGBrand.h), whatever accent is chosen; the rest keep the colors that say what they are.
    SGWithTile(toggle, @"circle.hexagongrid.fill", SGBrandUltraviolet());
    toggle.tileGlyph = SGMixDJBadge(YES, 18);

    SGModRow *suggestions = SGOptionRow(SGL(@"settings.mixdj.suggestions_only", @"Suggestions only"),
        SGL(@"settings.mixdj.suggestions_hint", @"Keep your playlist playing. Tap Play next on a DJ suggestion to queue just that song."), SGKeyMixDJSuggestions);
    suggestions.changed = ^(BOOL on) { SGMixDJSuggestionsChanged(); };
    SGWithTile(suggestions, @"hand.tap.fill", UIColor.systemBlueColor);

    SGModRow *review = SGActionRow(SGL(@"settings.mixdj.review", @"View suggestion"), nil, ^{ SGMixDJShowSheet(); });
    review.visible = ^BOOL { return SGMixDJSuggestionsOnly() && !SGMixDJSheetShowing(); };
    review.waitsOn = SGKeyMixDJ;
    SGWithTile(review, @"music.note.list", UIColor.systemBlueColor);

    SGModRow *vibe = SGStatActionRow(SGL(@"settings.mixdj.vibe", @"Vibe"), SGL(@"settings.mixdj.vibe_hint", @"One of your Spotify mixes, or none to follow the songs."),
                                     ^NSString *{ return SGMixDJVibeName() ?: SGL(@"settings.mixdj.follow", @"Follow the song"); }, ^{ SGMixDJShowSheet(); });
    SGWithTile(vibe, @"sparkles", SGBrandUltraviolet());

    // The artists Not this artist left out, each for about a month, and a way to let one back early.
    SGModRow *bans = SGStatActionRow(SGL(@"settings.mixdj.excluded", @"Not for now"), SGL(@"settings.mixdj.excluded_hint", @"Artists you asked the DJ to leave out. Tap to let one back early."),
        ^NSString *{ return [NSString stringWithFormat:@"%lu", (unsigned long)SGMixDJTasteBans().count]; }, ^{
            NSArray<NSDictionary *> *list = SGMixDJTasteBans();
            if (!list.count) return;
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.restore_title", @"Let an artist back?")
                message:SGL(@"settings.mixdj.restore_hint", @"The DJ may pick them again from the next song it chooses.") preferredStyle:UIAlertControllerStyleActionSheet];
            sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            for (NSDictionary *ban in list) {
                NSInteger days = [ban[@"days"] integerValue];
                NSString *title = [NSString stringWithFormat:@"%@, %ld day%@ left", ban[@"name"], (long)days, days == 1 ? @"" : @"s"];
                NSString *artistID = ban[@"id"];
                [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    SGMixDJLiftBan(artistID);
                    reload();
                }]];
            }
            [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            UIViewController *top = SGTopController();
            sheet.popoverPresentationController.sourceView = top.view;
            sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 0, 0);
            SGPresentDark(sheet);
            [top presentViewController:sheet animated:YES completion:nil];
        });
    bans.visible = ^BOOL { return SGMixDJTasteBans().count > 0; };
    SGWithTile(bans, @"hand.thumbsdown.fill", UIColor.systemRedColor);
    SGWithNew(bans, @"djNotForNow");

    // What the taste memory holds (MixDJTaste.h), in a sentence, and a way to start it over; the bans stay in Not for now.
    SGModRow *learned = SGStatActionRow(SGL(@"settings.mixdj.learned", @"What the DJ has learned"), SGMixDJTasteLearned(),
        ^NSString *{ return SGMixDJTasteRemembered() ? @"Forget" : @"Nothing yet"; }, ^{
            if (!SGMixDJTasteRemembered()) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.forget_title", @"Forget what the DJ learned?")
                message:SGL(@"settings.mixdj.forget_hint", @"The DJ forgets which artists and songs you skip, play through or play again, and learns again from your next "
                        @"picks. Artists in Not for now stay out until their time is up.")
                preferredStyle:UIAlertControllerStyleAlert];
            alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.forget", @"Forget") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                SGMixDJTasteReset();
                SGMixDJNote(@"taste: forgotten from DJ Settings; bans in force kept");
                reload();
            }]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    SGWithTile(learned, @"brain", SGColorRGB(0x64D2FF));
    SGWithNew(learned, @"djLearned");
    weakLearned = learned;

    SGModRow *onPlayer = SGSwitchRow(SGL(@"settings.mixdj.show", @"Show on player"), SGL(@"settings.mixdj.show_hint", @"A DJ button beside Lyrics under the player's controls."), SGKeyMixDJOnPlayer);
    onPlayer.visible = ^BOOL { return SGRedesignedUIStored(); };
    SGWithTile(onPlayer, @"rectangle.and.hand.point.up.left.fill", UIColor.systemGrayColor);

    SGModRow *sayWhy = SGSwitchRow(SGL(@"settings.mixdj.reason", @"Say why"), SGL(@"settings.mixdj.reason_hint", @"A note under the Dynamic Island as the DJ's pick starts."), SGKeyMixDJSayWhy);
    sayWhy.waitsOn = SGKeyMixDJ;
    SGWithTile(sayWhy, @"text.bubble.fill", UIColor.systemTealColor);

    SGModRow *talk = SGChoiceRow(SGL(@"settings.mixdj.talk", @"Talk"), SGL(@"settings.mixdj.talk_hint", @"The DJ speaks over the music, like a radio DJ."), SGKeyMixDJTalk, SGMixDJTalkChoices(),
                                 SGMixDJTalkSometimes);
    talk.choiceNotes = @[SGL(@"settings.mixdj.silent", @"The DJ stays quiet."),
                         @"Only when you pick a new vibe: \"Alright, time to mix it up…\"",
                         @"New vibes, each new set, and every other song.",
                         @"New vibes and every song the DJ picks."];
    SGWithTile(talk, @"waveform", UIColor.systemTealColor);

    SGModRow *voice = SGStatActionRow(SGL(@"settings.mixdj.voice", @"Voice"), SGL(@"settings.mixdj.voice_hint", @"Each vibe gets its own DJ with a name to suit it."),
                                      ^NSString *{ return SGMixDJVoiceName(); }, ^{ SGMixDJChooseVoice(reload); });
    voice.visible = ^BOOL { return SGMixDJTalkMode() != SGMixDJTalkOff; };
    SGWithTile(voice, @"person.wave.2.fill", SGColorRGB(0xFFB340));

    SGModRow *eleven = SGStatActionRow(SGL(@"settings.mixdj.eleven", @"ElevenLabs key"), SGL(@"settings.mixdj.eleven_hint", @"A voice that sounds like a person, not a computer."),
                                       ^NSString *{ return SGMixDJElevenHasKey() ? @"Added" : @"None"; }, ^{ SGMixDJElevenAskForKey(^{
                                           SGMixDJElevenLoadCredits(reload);
                                           reload();
                                       }); });
    SGWithTile(eleven, @"waveform.circle.fill", UIColor.systemIndigoColor);
    SGModRow *credits = SGStatActionRow(SGL(@"settings.mixdj.used", @"Credits used"), creditsNote,
                                        ^NSString *{ return SGMixDJElevenToday() ?: @"—"; }, ^{ SGMixDJElevenLoadCredits(reload); });
    credits.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(credits, @"gauge.with.dots.needle.33percent", SGColorRGB(0x30D158));
    SGWithNew(credits, @"djElevenCredits");
    weakCredits = credits;
    SGModRow *dailyLimit = SGChoiceRow(SGL(@"settings.mixdj.limit", @"Daily limit"), SGL(@"settings.mixdj.limit_hint", @"Once today's credits reach it, new lines use the iPhone's voice until "
                                       @"midnight. Lines already saved still play."), SGKeyMixDJElevenDailyLimit, SGMixDJElevenDailyLimitChoices(), 0);
    dailyLimit.choiceNotes = @[SGL(@"settings.mixdj.budget", @"What is left, shared evenly over the days until your plan resets."),
                               @"About 2 new lines a day.", @"About 4 new lines a day.", @"About 8 new lines a day.",
                               @"About 16 new lines a day.", @"Only the month's credits limit the DJ."];
    dailyLimit.choiceFooter = SGL(@"settings.mixdj.cost", @"A new line is about 60 credits. A line the DJ has said before plays from the phone and costs none.");
    dailyLimit.chosen = ^(NSInteger index) { reload(); };
    dailyLimit.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(dailyLimit, @"calendar.badge.clock", SGColorRGB(0x30D158));
    SGWithNew(dailyLimit, @"djElevenDailyLimit");
    if (SGMixDJElevenHasKey()) SGMixDJElevenLoadCredits(reload);
    SGModRow *saved = SGStatActionRow(SGL(@"settings.mixdj.clips", @"Saved lines"), SGL(@"settings.mixdj.clips_hint", @"Clips kept on this iPhone: a line said again costs no credits. Tap to clear."),
                                      ^NSString *{ return [NSString stringWithFormat:@"%lu", (unsigned long)SGMixDJElevenSavedCount()]; }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.clear_title", @"Clear saved lines?")
            message:SGL(@"settings.mixdj.clear_hint", @"The DJ makes them again, with your credits, the next time it says them.") preferredStyle:UIAlertControllerStyleAlert];
        alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.clear", @"Clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            SGMixDJElevenClearSaved();
            reload();
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    saved.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(saved, @"tray.full.fill", SGColorRGB(0x8E8E93));

    // Shown only when it offers a choice: with a key, or Apple Intelligence on this iPhone. Without either, none of its
    // choices would do anything.
    SGModRow *brain = SGChoiceRow(SGL(@"settings.mixdj.brain", @"Brain"), brainNote, SGKeyMixDJBrain, SGMixDJBrainChoices(), SGMixDJBrainAutomatic);
    brain.choiceNotes = @[SGL(@"settings.mixdj.automatic", @"Apple Intelligence on this iPhone first, Claude when it can't answer well and a key is added."),
                          SGL(@"settings.mixdj.ondevice", @"Apple Intelligence only, song by song. Claude still makes vibes and transitions when asked."),
                          SGL(@"settings.mixdj.claude_only", @"Claude only, as before. Needs a key.")];
    brain.choiceFooter = SGL(@"settings.mixdj.brain_hint", @"Apple Intelligence needs an iPhone 15 Pro or later with Apple Intelligence on. Nothing it is given leaves the "
                         @"phone. Claude plans whole sets (Opus, Sonnet) and makes vibes; Apple Intelligence picks one song at a time.");
    brain.chosen = ^(NSInteger index) {
        SGMixDJPrewarmBrain();
        reload();
    };
    brain.visible = ^BOOL { return SGMixDJHasKey() || !SGMixDJOnDeviceUnavailable(); };
    SGWithTile(brain, @"brain.head.profile", UIColor.systemIndigoColor);
    SGWithNew(brain, @"djBrain");
    weakBrain = brain;

    SGModRow *key = SGStatActionRow(SGL(@"settings.mixdj.claude_key", @"Claude API key"), keyNote,
                                    ^NSString *{ return !SGMixDJHasKey() ? @"None" : SGMixDJClaudePaused() ? @"On hold" : @"Added"; },
                                    ^{ SGMixDJAskForKey(reload); });
    SGWithTile(key, @"key.fill", SGColorRGB(0xD97757));
    weakKey = key;

    SGModRow *model = SGChoiceRow(SGL(@"settings.mixdj.model", @"Model"), modelNote, SGKeyMixDJModel, SGMixDJModels(), 0);
    weakModel = model;
    // Opus and Sonnet plan a set at a time (one request for the next 15 songs, ordered so each blends into the next);
    // Haiku picks one song at a time (one small request per song).
    model.choiceNotes = @[SGL(@"settings.mixdj.plan_hint", @"Plans 15 songs at a time, ordered to blend. One request an hour or so."),
                          @"Plans 15 songs at a time, a little less careful, for less.",
                          @"Picks one song at a time. The quickest and cheapest per request."];
    model.visible = ^BOOL { return SGMixDJHasKey(); };
    // Another model is asked in place of one the key may not use (its hold stays on it).
    model.chosen = ^(NSInteger index) { reload(); };
    SGWithTile(model, @"cpu", SGColorRGB(0x8E8E93));
    noteRows();
    // A hold starting or ending, or an artist left out or let back (from the player or the sheet), while the page is open:
    // its rows say so (only then, so nothing else reloads under a tap).
    __block NSString *heldShown = SGMixDJHasKey() ? SGMixDJClaudeProblem() : nil;
    __block NSUInteger bansShown = SGMixDJTasteBans().count;
    __block id heldToken = [NSNotificationCenter.defaultCenter addObserverForName:SGMixDJChangedNotification object:nil queue:nil
                                                                        usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakPage) {
                if (heldToken) [NSNotificationCenter.defaultCenter removeObserver:heldToken];
                heldToken = nil;
                return;
            }
            [weakHeader refresh];
            NSString *held = SGMixDJHasKey() ? SGMixDJClaudeProblem() : nil;
            NSUInteger bans = SGMixDJTasteBans().count;
            if ((held == heldShown || [held isEqualToString:heldShown]) && bans == bansShown) return;
            heldShown = held;
            bansShown = bans;
            reload();
        });
    }];

    // Planned only while AutoMix is on too (MixDJTransitions.h), and off until switched on: AutoMix's own chooser plans
    // them Spotify's way without it. The switch shows with a key, as the model does.
    SGModRow *transitions = SGOptionRow(SGL(@"settings.mixdj.transitions", @"Plan transitions"), SGL(@"settings.mixdj.transitions_hint", @"Claude chooses where each song hands over and how it sounds, in "
                                        @"place of AutoMix's own Spotify-style choice. A request per new pair."), SGKeyMixDJTransitions);
    transitions.visible = ^BOOL { return SGMixDJHasKey(); };
    transitions.changed = ^(BOOL on) { reload(); };
    SGWithTile(transitions, @"arrow.triangle.merge", SGBrandUltraviolet());
    SGWithNew(transitions, @"djPlanTransitions");

    // Each pair of songs is planned once and kept (SGAutoMixPairs.h), so a pair heard again costs no request; this
    // has Claude plan them afresh, as after a change to how it plans.
    SGModRow *replan = SGStatActionRow(SGL(@"settings.mixdj.replan", @"Plan again"), SGL(@"settings.mixdj.replan_hint", @"Claude plans each pair of songs once and keeps it. Forget them to plan afresh."),
        ^NSString *{
            NSUInteger count = SGAutoMixPairPlannedCount();
            return count ? [NSString stringWithFormat:@"%lu kept", (unsigned long)count] : @"None";
        }, ^{
            NSUInteger count = SGAutoMixPairPlannedCount();
            if (!count) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.replan_title", @"Plan transitions again?")
                message:[NSString stringWithFormat:@"Claude forgets the %lu transition%@ it planned, and plans each again, with a request, the next time the DJ queues it.",
                         (unsigned long)count, count == 1 ? @"" : @"s"]
                preferredStyle:UIAlertControllerStyleAlert];
            alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.replan", @"Plan again") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                SGAutoMixPairForgetPlanned();
                SGMixDJNote(@"transitions: Claude's plans forgotten, each planned again");
                reload();
            }]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    replan.visible = ^BOOL { return SGMixDJHasKey() && SGFlag(SGKeyMixDJTransitions, NO); };
    SGWithTile(replan, @"arrow.clockwise", UIColor.systemGrayColor);

    SGModRow *log = SGActionRow(SGL(@"settings.mixdj.log", @"Copy DJ log"), SGL(@"settings.mixdj.log_hint", @"What the DJ asked for and picked this session, to paste into a report."), ^{
        UIPasteboard.generalPasteboard.string = SGMixDJLog();
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    });
    SGWithTile(log, @"doc.on.doc.fill", UIColor.systemGrayColor);

    NSString *how = SGL(@"settings.mixdj.how", @"The DJ uses your vibe, tempo and key to find a match. Songs you queue yourself come first. Switching modes leaves your queue intact.");
    NSString *claude = @"Without a key, the DJ does everything on this iPhone: it picks by tempo, key and your taste, plans sets "
                       @"that build and ease, names each vibe's DJ and writes what it says. Nothing leaves the phone.\n\n"
                       @"With a key, Claude Opus or Sonnet plans the next 15 songs in one request, ordered so each blends into "
                       @"the next; Haiku picks one song per request. Requests go to Anthropic on your key, with the names, "
                       @"artists, tempos and keys of the songs it chooses from. AutoMix plans each transition itself, the way "
                       @"Spotify's Automix does, from both songs' maps. Turn on Plan transitions to have Haiku "
                       @"choose where each song hands over to the DJ's pick, from both songs' sections (their times, loudness, tempo "
                       @"and key), unless you set that transition yourself. Each pair is planned once and kept, so songs heard together "
                       @"again cost no request; Plan again forgets them. Nothing else leaves the phone, and the key stays in this "
                       @"iPhone's Keychain. On an iPhone with Apple Intelligence, it picks one song at a time and names each "
                       @"vibe's DJ with nothing sent anywhere (Brain). Whenever Claude or Apple Intelligence can't answer, the DJ "
                       @"carries on with its own picks, sets and lines.";
    NSString *talkNote = @"Every vibe has its own DJ, named to suit it, who says when the mood changes and introduces "
                         @"songs as they start. The music dips while the DJ talks. With a Claude key, Claude Haiku names the "
                         @"DJ and writes its mood lines, and the model picking songs writes the rest. With an ElevenLabs "
                         @"key the DJ speaks in a voice that sounds like a person, and each line uses your ElevenLabs credits "
                         @"(about one per letter): Mood changes or Every few songs keeps a free plan going all month. The "
                         @"lines, which name songs and artists, are sent to ElevenLabs. Without a key the voice is your iPhone's. "
                         @"Without a Claude key the DJ writes its own lines from what it knows about each song: where it came "
                         @"from, how it blends, and how often you play the artist.";
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"menu.dj", @"DJ") intro:nil sections:@[
        SGNotedSection(nil, @[toggle, suggestions, review, vibe, learned, bans, onPlayer, sayWhy], how),
        SGNotedSection(SGL(@"settings.mixdj.voice", @"Voice"), @[talk, voice, eleven, credits, dailyLimit, saved], talkNote),
        // Built each time the page opens, so the title follows the key.
        SGNotedSection(SGMixDJHasKey() || !SGMixDJOnDeviceUnavailable() ? SGL(@"settings.mixdj.brain", @"Brain") : SGL(@"settings.mixdj.optional", @"Claude (optional)"),
                       @[brain, key, model, transitions, replan], claude),
        SGNotedSection(nil, @[log], nil),
    ] footer:nil];
    page.banner = header;
    page.navigationItem.title = @"";
    page.navigationItem.backButtonTitle = page.title;
    page.tiles = YES;
    weakPage = page;
    return page;
}
