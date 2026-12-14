// The DJ's Claude: one Messages API request per pick, on the user's own key, kept in this iPhone's Keychain only
// (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, so neither a backup nor another device has it). The answer is
// held to {pick, line} by output_config.format; effort is low, a choice among a list being a light task (medium for a
// transition). Opus and Sonnet 5.5 send a refusal on to the server's default fallback; Haiku has none. Nothing but song
// names, artists, tempos, keys and the songs' sections (their times, loudness, tempo and key) is sent.
//
// The single pick and the DJ of a mood can be answered on the iPhone instead (MixDJOnDevice.swift, Apple
// Intelligence), as SGKeyMixDJBrain says: Automatic asks the iPhone first and Claude (with a key) when its answer
// fails a check, it declines, the prompt is too long or the system limits it; On iPhone never asks Claude for them.
// A set, vibes and a transition are Claude's alone.
#import "Core/SGGlass.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "MixDJ.h"
#import "MixDJClaude.h"
#import "EchoPlaylist.h"
#import "MixDJOnDevice.h"
#import "Shared/AutoMix/SGAutoMixPlan.h"

static NSString *const kService = @"Spotifix.DJ.Claude", *const kAccount = @"api-key";

// The bigger models plan a set of songs at once, in play order; Haiku picks one song at a time.
typedef struct {
    __unsafe_unretained NSString *model, *name;
    BOOL fallback, sets;
} SGMixDJModel;

static const SGMixDJModel kModels[] = {
    {@"claude-opus-5-5", @"Claude Opus 5.5", YES, YES},
    {@"claude-sonnet-5-5", @"Claude Sonnet 5.5", YES, YES},
    {@"claude-haiku-5-5", @"Claude Haiku 5.5", NO, NO},
};
// The hold on Claude requests (see "when Claude can't answer" below), declared here for the key's alert.
typedef NS_ENUM(NSInteger, SGClaudeHold) {
    SGClaudeHoldNone,
    SGClaudeHoldCredits,
    SGClaudeHoldBilling,
    SGClaudeHoldKey,
    SGClaudeHoldBusy,
    SGClaudeHoldModel,   // the key may not use one model (403): only that model is held (sg_modelHolds)
};
// The hold on every model (credits, billing, the key, busy); never SGClaudeHoldModel.
static SGClaudeHold sg_hold;
static NSDate *sg_holdUntil;
// Model holds: each model the key may not use (a 403), until when. Only requests to that model wait, whatever job they
// are for (the chosen model's picks, sets and vibes; Haiku's transitions and DJs of a mood), so choosing another model
// asks that one and a hold on Haiku stays while transitions still use it. They are for the key sg_modelHoldKey.
static NSMutableDictionary<NSString *, NSDate *> *sg_modelHolds;
static NSUInteger sg_modelHoldKey;
static NSUInteger sg_busyStreak;
// How a request the hold stopped fails, for the log; never shown (SGMixDJClaudeHeldError).
static NSString *const kNotAsked = @"not asked: ";
// How the request whose answer started (or renewed) a hold fails: the same, it is the hold's to say.
static NSString *const kHeldBy = @"held: ";

static const NSInteger kModelCount = sizeof(kModels) / sizeof(kModels[0]);

static const SGMixDJModel *chosenModel(void) {
    NSInteger index = SGInt(SGKeyMixDJModel, 0);
    return &kModels[index >= 0 && index < kModelCount ? index : 0];
}

NSArray<NSString *> *SGMixDJModels(void) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSInteger i = 0; i < kModelCount; i++) [names addObject:kModels[i].name];
    return names;
}

NSString *SGMixDJModelName(void) {
    return chosenModel()->name;
}

#pragma mark - the key

static NSDictionary *keyQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: kService, (__bridge id)kSecAttrAccount: kAccount};
}

static NSString *storedKey(void) {
    NSMutableDictionary *query = [keyQuery() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &data) != errSecSuccess || !data) return nil;
    NSString *value = [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
    return value.length ? value : nil;
}

static void storeKey(NSString *value) {
    SecItemDelete((__bridge CFDictionaryRef)keyQuery());
    if (!value.length) return;
    NSMutableDictionary *item = [keyQuery() mutableCopy];
    item[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) SGMixDJNote([NSString stringWithFormat:@"the Claude key could not be kept (%d)", (int)status]);
}

BOOL SGMixDJHasKey(void) {
    return storedKey() != nil;
}

static void tell(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

void SGMixDJAskForKey(void (^changed)(void)) {
    BOOL stored = SGMixDJHasKey();
    NSString *message = @"Copy your API key from the Claude Console, then tap Paste key. It stays in this iPhone's Keychain. "
                        @"Each pick sends Claude the names of the songs it chooses from, and is billed to that key.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.claude_key", @"Claude API key") message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.paste_key", @"Paste key") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        // A key copied with quotes around it, as from a code sample, is taken without them.
        NSMutableCharacterSet *around = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [around addCharactersInString:@"\"'“”‘’"];
        UIPasteboard *board = UIPasteboard.generalPasteboard;
        NSString *key = [board.string stringByTrimmingCharactersInSet:around];
        if (![key hasPrefix:@"sk-ant-"] || [key rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) {
            tell(@"No key on the clipboard", @"Copy the API key (it starts with sk-ant-), then tap Paste key again.");
            return;
        }
        storeKey(key);
        sg_hold = SGClaudeHoldNone;
        sg_holdUntil = nil;
        [sg_modelHolds removeAllObjects];
        sg_busyStreak = 0;
        // Left on the clipboard, Universal Clipboard would hand the key on to the user's other devices.
        board.items = @[];
        SGMixDJNote(@"a Claude key was added");
        if (changed) changed();
    }]];
    if (stored) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.remove_key", @"Remove key") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            storeKey(nil);
            SGMixDJNote(@"the Claude key was removed");
            if (changed) changed();
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

#pragma mark - the pick

static NSString *const kSystem =
    @"You are the DJ of a personal music app. Each time a song plays, you choose the one song to play after it from a "
    @"short numbered list. The app has already taken these from Spotify's lists for this song and this listener (the "
    @"song's radio, their vibe, their Discover Weekly, Release Radar and Daily Mixes) and matched them to the song "
    @"playing the way Spotify's mixing does: a tempo within about 10% (or half or double) and a key on or next to it on "
    @"the Camelot wheel, so the blend is taken care of. Choose for this listener:\n"
    @"- Favour the less obvious fit: a song that suits their own taste (the vibe, artists they play, their Discover "
    @"Weekly or Release Radar) over the famous hit everyone has heard. Take a well known song only when nothing else "
    @"fits as well.\n"
    @"- Fit the vibe when one is given: the listener chose it from their own Spotify mixes, and the songs listed from "
    @"it show its mood, genre and era. A candidate marked \"in the vibe\" is in that mix.\n"
    @"- Do not pick the artist playing now or one of the last few artists played, unless nothing else fits.\n"
    @"- Between two that suit equally, take the one with the closer tempo and key, and ease the energy, not jump it.\n"
    @"Answer with the candidate's number as pick, and line: one short sentence (at most 90 characters) the listener "
    @"sees as the song starts, saying why it comes next, in a friendly DJ's voice. The DJ may also say it out loud "
    @"after the song's name, so write it to be spoken: no emoji, symbols or quotation marks, and do not start with the "
    @"song's name.";

// A set: the songs of the next hour, for the bigger models; the app orders them (MixDJ.x's orderSet). One request.
static NSString *const kSetSystem =
    @"You are the DJ of a personal music app. A song is playing; choose the songs for the set that follows it from a "
    @"numbered list. The app has already taken these from Spotify's lists for this song and this listener (the song's "
    @"radio, their vibe, their Discover Weekly, Release Radar and Daily Mixes) and matched them to the song playing the "
    @"way Spotify's mixing does: a tempo within about 10% (or half or double) and a key on or next to it on the Camelot "
    @"wheel. The app puts the songs you choose in order itself, by tempo, key and energy, so choose the songs, not the "
    @"order:\n"
    @"- Favour the less obvious fits: songs that suit this listener's own taste (the vibe, artists they play, their "
    @"Discover Weekly or Release Radar) over famous hits everyone has heard. A well known song or two is fine; a set of "
    @"them is not.\n"
    @"- Fit the vibe when one is given: the listener chose it from their own Spotify mixes, and the songs listed from it "
    @"show its mood, genre and era. A candidate marked \"in the vibe\" is in that mix.\n"
    @"- Two songs by one artist at most. Use each candidate at most once. Leave out one that does not belong.\n"
    @"Answer with songs: each with its candidate number as pick and line: one short sentence (at most 90 characters) the "
    @"listener sees as that song starts, saying why it belongs in the set, in a friendly DJ's voice; the app decides "
    @"where it plays, so do not say what comes before or after it. Also intro: what the DJ says out loud as the set "
    @"begins, one or two short sentences (at most 170 "
    @"characters) on where the set is heading, casual and warm, like a radio DJ; the app adds the first song's name "
    @"after it. The DJ may say the lines out loud too, so write them all to be spoken: no emoji, symbols or quotation "
    @"marks, and do not start a line with the song's name.";

// The DJ of a mood: a name and a voice that suit it, and what it says as the mood changes. Haiku, whichever model
// picks the songs: a short answer wanted at once.
static NSString *const kPersonaSystem =
    @"You voice the DJ of a personal music app, who talks over the music between songs like a radio DJ. The listener "
    @"just picked a new mood. Answer with:\n"
    @"- name: the DJ's name for this mood, one or two words that suit it (a late night mix might get Velvet, a gym mix "
    @"Blaze). Not a real person, artist or DJ, and without the word DJ.\n"
    @"- voice: female or male, whichever suits the name.\n"
    @"- line: what the DJ says out loud right now, one or two short sentences, at most 170 characters. Start with "
    @"Alright, time to mix it up, or a fresh take on it, say the DJ's name, and tease the new mood from the artists or "
    @"feel given. Warm, casual, confident. A speech synthesizer says it, so no emoji, symbols, abbreviations, hashtags "
    @"or quotation marks.\n"
    @"- segues: eight different things this DJ says between songs in this mood, each a short sentence of at most 60 "
    @"characters, in the DJ's voice and the mood's feel (Keep that glow going. / Stay with me, this one hits.). Never "
    @"a song, artist or album name, a number or a time of day: each is recorded once and said again with any song.";

// Vibes: moods and genres the listener's own songs fall into, for the DJ to play from. Seldom asked, so the DJ's
// own model, whichever it is.
static NSString *const kVibesSystem =
    @"You are the DJ of a personal music app. From what the listener actually plays, make six vibes for the DJ to play: "
    @"moods or genres their songs fall into. Each vibe is seeded with songs from the numbered list; the app then plays "
    @"those songs and others like them.\n"
    @"- The first vibe is the genre and feel of the song playing now, named for it, seeded with that song and the "
    @"listener's songs closest to it. When nothing is playing, it is what they play most.\n"
    @"- The other five cover the range of what they listen to, distinct from each other. Favour what their Spotify "
    @"mixes (listed) miss, and be specific where their songs allow (Bedroom Pop, UK Garage, Late Night R&B rather "
    @"than Pop or Chill), but never a genre their songs do not show.\n"
    @"- name: one to three words, title case, without the words Mix, Vibe or Playlist.\n"
    @"- detail: what it feels like, at most 32 characters, no ending punctuation (Hazy synths for late drives).\n"
    @"- seeds: four to eight song numbers that define it, the most typical first. Use each song in one vibe at most.";

// A transition: where AutoMix leaves the song playing and joins the DJ's pick, and how the handover sounds. Haiku,
// whichever model picks: one small request per song. What it is told of AutoMix's sounds is SGAutoMixPlan.h's.
static NSString *const kTransitionSystem =
    @"You plan one transition for a music app's AutoMix, which mixes the song playing (A) into the next song (B) like a "
    @"DJ. You get both songs' analysis from Spotify: length, tempo, key (also as Camelot), loudness, and a table of "
    @"sections, each with its start, the bar it starts on, its length in bars, its loudness, tempo and key, and how "
    @"sure the analysis is of it. Use what you know of the songs too: their genre, where the vocals are, how they are built.\n"
    @"\nHow AutoMix plays it: B starts some bars before its entry and plays under A (up to the listener's transition "
    @"length), beat matched when the tempos allow. A's exit and B's entry land on the same downbeat, the cue; then A goes "
    @"in a beat or two, or rings on with an echo or reverb. So the exit is where you leave A (the end of what is kept of "
    @"it), the entry is where B is fully in, and the bars of B just before its entry play under A's last bars. Times are "
    @"seconds from each song's start; the app moves each to the nearest bar start. -1 leaves one to AutoMix.\n"
    @"\nPhrases: songs move in phrases of 8, 16 or 32 bars, and section starts mark them. Leave A at the end of a phrase "
    @"(a section start, or 8 or 16 bars after one) and join B on a phrase start, so the change lands where the ear "
    @"expects one. Never leave A mid-phrase or mid-line. The best exits: the end of a chorus or drop, or the start of "
    @"A's outro. The best entries: the end of B's intro (its first verse, chorus or drop), or B's very start when its "
    @"intro is short or the point of the song.\n"
    @"\nReading the table: a quiet first section is the intro; rising sections a build; the loudest the chorus or drop; "
    @"a dip mid-song a breakdown; a quieter or fading last section the outro. A short section with low confidence, or a "
    @"tempo or key unlike the rest, is often a fill, a transition or a free-time part.\n"
    @"\nEase every handover: B grows in while some of A (its beat, its pads, or an echo of it) carries on under it, "
    @"never A stopping dead with B in whole at once.\n"
    @"\nVocals: two vocals at once clash. Lay B's instrumental intro under A's instrumental outro or the end of its last "
    @"chorus, never under a verse. When both are vocal throughout (most pop, rap, R&B), keep the voices apart: leave A "
    @"at the end of a line and phrase, join B on an instrumental intro or a phrase start, and thin A with a filter "
    @"sweep (or echo it out) so its voice is gone as B's comes in.\n"
    @"\nTempo (half or double time counts as the same): within about 6%, a long beat-matched blend. From 6 to 12%, a "
    @"shorter one. Beyond 12% AutoMix cannot beat-match and cuts on the bar whatever you choose: pick effect echo (reverb "
    @"for a big change of mood) so A rings out over B as B rises in, and make both points strong downbeats.\n"
    @"\nKey: the same Camelot number, or one step round with the same letter, or the same number with the other letter, "
    @"blend for a long time. Clashing keys sound sour held together: keep the overlap short, thin A with a filter sweep, "
    @"or echo out.\n"
    @"\nEnergy: keep it or nudge it up. Leave A at a loud point into B's build or drop, or let a calm outro settle into "
    @"a calm intro. Do not drop from A's peak into a quiet intro unless the music is clearly winding down. Mark a big "
    @"change of genre or mood with an echo or reverb out rather than hiding it.\n"
    @"\nWhere: play most of A. Leave it in its last third unless it has a long outro or a long repeat at its end, and "
    @"always within the exit window given. Do not join B so late that its best part is missed: within the entry window, "
    @"usually at the end of its intro. AutoMix's own choices are given; keep one when it is already right.\n"
    @"\nThe sound, each also automatic (AutoMix's own; for the effect, none):\n"
    @"- volume rise: B rises under A, and A goes on the cue. AutoMix's own for two beat-matched dance tracks.\n"
    @"- volume fade: B comes in early and A fades away under it over the whole blend. Smooth, for songs that blend long.\n"
    @"- volume crossfade: both evenly. For ambient, acoustic or piano songs, or no steady beat, where beats need not meet.\n"
    @"- eq bass_swap: B's bass held back until the cue, then swapped for A's, A's voice dipped. For two four-on-the-floor "
    @"tracks (house, techno, disco, dance pop), so two kicks and basslines never fight.\n"
    @"- eq filter_sweep: A thinned by a rising high-pass while B opens up. Into B's build or drop, or for clashing keys.\n"
    @"- eq full: no filters. For acoustic, ambient or sparse songs.\n"
    @"- effect echo: A's last beat echoes on over B as B rises in. For tempos AutoMix cannot match, a key clash, a vocal "
    @"ending on a phrase, hard-hitting songs like rap.\n"
    @"- effect reverb: A washes out in a large reverb. For a big change of mood or genre, or leaving a big, airy song.\n"
    @"\nAnswer with exit and entry in seconds, volume, eq and effect, and why: one short sentence (at most 100 "
    @"characters) the listener reads, on how the handover goes (Bass swap out of the last chorus into the drop). No song "
    @"or artist names.";

// The names Claude answers with, each list in its enum's order (SGAutoMixPlan.h), so a name's index is its value.
_Static_assert(SGAutoMixVolumeCut == 4 && SGAutoMixEQFull == 3 && SGAutoMixEffectReverb == 2, "the names below follow SGAutoMixPlan.h");
static NSArray<NSString *> *volumeNames(void) {
    return @[@"automatic", @"rise", @"fade", @"crossfade", @"cut"];
}
static NSArray<NSString *> *eqNames(void) {
    return @[@"automatic", @"bass_swap", @"filter_sweep", @"full"];
}
static NSArray<NSString *> *effectNames(void) {
    return @[@"automatic", @"echo", @"reverb"];
}

static NSDictionary *transitionSchema(void) {
    // Claude is not offered cut: AutoMix cuts only where the tempos leave nothing else, and then eases it in
    // (SGAutoMixPlanStyle). volumeNames() keeps it, so each name's index stays its enum value.
    NSArray<NSString *> *volumes = [volumeNames() filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != 'cut'"]];
    return @{@"type": @"object",
             @"properties": @{@"exit": @{@"type": @"number"}, @"entry": @{@"type": @"number"},
                              @"volume": @{@"type": @"string", @"enum": volumes},
                              @"eq": @{@"type": @"string", @"enum": eqNames()},
                              @"effect": @{@"type": @"string", @"enum": effectNames()},
                              @"why": @{@"type": @"string"}},
             @"required": @[@"exit", @"entry", @"volume", @"eq", @"effect", @"why"], @"additionalProperties": @NO};
}

static NSDictionary *vibesSchema(void) {
    NSDictionary *vibe = @{@"type": @"object",
                           @"properties": @{@"name": @{@"type": @"string"}, @"detail": @{@"type": @"string"},
                                            @"seeds": @{@"type": @"array", @"items": @{@"type": @"integer"}}},
                           @"required": @[@"name", @"detail", @"seeds"], @"additionalProperties": @NO};
    return @{@"type": @"object", @"properties": @{@"vibes": @{@"type": @"array", @"items": vibe}},
             @"required": @[@"vibes"], @"additionalProperties": @NO};
}

static NSDictionary *pickSchema(void) {
    return @{@"type": @"object",
             @"properties": @{@"pick": @{@"type": @"integer"}, @"line": @{@"type": @"string"}},
             @"required": @[@"pick", @"line"], @"additionalProperties": @NO};
}

static NSDictionary *setSchema(void) {
    return @{@"type": @"object",
             @"properties": @{@"intro": @{@"type": @"string"}, @"songs": @{@"type": @"array", @"items": pickSchema()}},
             @"required": @[@"intro", @"songs"], @"additionalProperties": @NO};
}

static NSDictionary *personaSchema(void) {
    return @{@"type": @"object",
             @"properties": @{@"name": @{@"type": @"string"}, @"voice": @{@"type": @"string", @"enum": @[@"female", @"male"]},
                              @"line": @{@"type": @"string"}, @"segues": @{@"type": @"array", @"items": @{@"type": @"string"}}},
             @"required": @[@"name", @"voice", @"line", @"segues"], @"additionalProperties": @NO};
}

static NSMutableURLRequest *request(const SGMixDJModel *model, NSString *system, NSDictionary *schema, NSString *prompt, NSString *key, BOOL fallback,
                                    NSString *effort) {
    NSMutableDictionary *body = [@{@"model": model->model, @"max_tokens": @16000, @"system": system,
                                   @"messages": @[@{@"role": @"user", @"content": prompt}],
                                   @"output_config": @{@"effort": effort, @"format": @{@"type": @"json_schema", @"schema": schema}}} mutableCopy];
    if (fallback && model->fallback) body[@"fallbacks"] = @"default";
    NSMutableURLRequest *http = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.anthropic.com/v1/messages"]];
    http.HTTPMethod = @"POST";
    // A set is a longer answer than a pick.
    http.timeoutInterval = 60;
    http.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [http setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [http setValue:key forHTTPHeaderField:@"x-api-key"];
    [http setValue:@"2026-10-21" forHTTPHeaderField:@"anthropic-version"];
    if (fallback && model->fallback) [http setValue:@"server-side-fallback-2026-07-01" forHTTPHeaderField:@"anthropic-beta"];
    return http;
}

static NSString *errorText(id reply) {
    id error = [reply isKindOfClass:NSDictionary.class] ? reply[@"error"] : nil;
    id message = [error isKindOfClass:NSDictionary.class] ? error[@"message"] : nil;
    return [message isKindOfClass:NSString.class] ? message : nil;
}

static NSString *errorType(id reply) {
    id error = [reply isKindOfClass:NSDictionary.class] ? reply[@"error"] : nil;
    id type = [error isKindOfClass:NSDictionary.class] ? error[@"type"] : nil;
    return [type isKindOfClass:NSString.class] ? type : nil;
}

#pragma mark - when Claude can't answer

// An answer that says no request will do for a while stops them all, so the DJ goes straight to its own picks, sets,
// lines and vibes rather than waiting on each request to fail: out of credits or a billing problem for an hour, a key
// Anthropic does not accept until the key changes, and a rate limit or overload for a short backoff (the server's
// retry-after, else 30 s doubling to 5 min). Main queue.
// The key the hold is for (a hash, never the key): a key held as not accepted is held until another is added.
static NSUInteger sg_holdKey;
static const NSTimeInterval kCreditsHold = 3600, kBusyFirst = 30, kBusyMost = 300;

static NSUInteger keyHash(NSString *key) {
    NSUInteger hash = 5381;
    for (NSUInteger i = 0; i < key.length; i++) hash = hash * 33 + [key characterAtIndex:i];
    return hash;
}

static NSString *clockText(NSDate *date) {
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
}

static NSString *modelNamed(NSString *modelID) {
    for (NSInteger i = 0; i < kModelCount; i++) if ([kModels[i].model isEqualToString:modelID]) return kModels[i].name;
    return @"this model";
}

static void postChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
    });
}

// The hold on every model, cleared once it is over or the key it was for is gone. The sheet and settings hear of it as
// it clears (on main, after the caller is done).
static SGClaudeHold currentHold(void) {
    if (sg_hold == SGClaudeHoldNone) return SGClaudeHoldNone;
    BOOL over = sg_hold == SGClaudeHoldKey ? keyHash(storedKey() ?: @"") != sg_holdKey : sg_holdUntil.timeIntervalSinceNow <= 0;
    if (over) {
        if (sg_hold != SGClaudeHoldBusy) SGMixDJNote(@"Claude is asked again");
        sg_hold = SGClaudeHoldNone;
        sg_holdUntil = nil;
        postChanged();
    }
    return sg_hold;
}

// Whether `model` is held on its own (the key may not use it), the holds that are over or for another key cleared first.
static BOOL modelHeld(NSString *model) {
    if (!sg_modelHolds.count) return NO;
    BOOL keyGone = keyHash(storedKey() ?: @"") != sg_modelHoldKey;
    NSMutableArray<NSString *> *over = [NSMutableArray array];
    [sg_modelHolds enumerateKeysAndObjectsUsingBlock:^(NSString *held, NSDate *until, BOOL *stop) {
        if (keyGone || until.timeIntervalSinceNow <= 0) [over addObject:held];
    }];
    if (over.count) {
        [sg_modelHolds removeObjectsForKeys:over];
        for (NSString *held in over) SGMixDJNote([NSString stringWithFormat:@"Claude: %@ is asked again", modelNamed(held)]);
        postChanged();
    }
    return sg_modelHolds[model] != nil;
}

// Whether a request to `model` is held now: by a hold on every model or by its own.
static BOOL heldFor(const SGMixDJModel *model) {
    return currentHold() != SGClaudeHoldNone || modelHeld(model->model);
}

// The hold that matters to what the DJ does now: one on every model, else the chosen model's own. A hold on Haiku alone
// while another model is chosen is not said: only transitions and the DJ of a mood wait, and the DJ does those itself.
static SGClaudeHold holdNow(void) {
    SGClaudeHold hold = currentHold();
    return hold != SGClaudeHoldNone ? hold : modelHeld(chosenModel()->model) ? SGClaudeHoldModel : SGClaudeHoldNone;
}

// Said as when the DJ asks again, never as when credits come back: Anthropic does not say that.
NSString *SGMixDJClaudeProblem(void) {
    switch (holdNow()) {
        case SGClaudeHoldNone: return nil;
        case SGClaudeHoldCredits: return [NSString stringWithFormat:@"Claude is out of credits. The DJ tries again at %@", clockText(sg_holdUntil)];
        case SGClaudeHoldBilling: return [NSString stringWithFormat:@"Claude has a billing problem. The DJ tries again at %@", clockText(sg_holdUntil)];
        case SGClaudeHoldKey: return @"Claude doesn't accept this key. Change it in DJ settings";
        case SGClaudeHoldBusy: return @"Claude is busy. The DJ tries again in a moment";
        case SGClaudeHoldModel: return [NSString stringWithFormat:@"This key can't use %@. Choose another model in DJ settings", chosenModel()->name];
    }
    return nil;
}

NSString *SGMixDJClaudeTryAgain(void) {
    switch (holdNow()) {
        case SGClaudeHoldNone: return nil;
        case SGClaudeHoldCredits: return [NSString stringWithFormat:@"Claude is out of credits. Try again after %@.", clockText(sg_holdUntil)];
        case SGClaudeHoldBilling: return [NSString stringWithFormat:@"Claude has a billing problem. Try again after %@.", clockText(sg_holdUntil)];
        case SGClaudeHoldKey: return @"Check your Claude key in DJ settings.";
        case SGClaudeHoldBusy: return @"Claude is busy. Try again in a moment.";
        case SGClaudeHoldModel: return @"Check your Claude model in DJ settings.";
    }
    return nil;
}

BOOL SGMixDJClaudePaused(void) {
    return heldFor(chosenModel());
}

BOOL SGMixDJClaudeTransitionsPaused(void) {
    return heldFor(&kModels[kModelCount - 1]);
}

BOOL SGMixDJClaudeBriefHold(void) {
    return currentHold() == SGClaudeHoldBusy;
}

BOOL SGMixDJClaudeModelHold(void) {
    return holdNow() == SGClaudeHoldModel;
}

BOOL SGMixDJClaudeHeldError(NSString *error) {
    return [error isKindOfClass:NSString.class] && ([error hasPrefix:kNotAsked] || [error hasPrefix:kHeldBy]);
}

// Which hold an error answer calls for, from its status and the error's type (and, for a 400, its message: Anthropic
// says "credit balance is too low" as an invalid request). Billing only on 402, billing_error or such a 400; a 403 or
// permission_error is the key not allowed this model, which holds that model alone.
static SGClaudeHold holdFor(NSInteger status, NSString *type, NSString *message) {
    NSString *says = message.lowercaseString ?: @"";
    if (status == 401 || [type isEqualToString:@"authentication_error"]) return SGClaudeHoldKey;
    if (status == 402 || [type isEqualToString:@"billing_error"]) return [says containsString:@"credit"] ? SGClaudeHoldCredits : SGClaudeHoldBilling;
    if (status == 400 && ([says containsString:@"credit balance"] || [says containsString:@"out of credits"])) return SGClaudeHoldCredits;
    if (status == 400 && [says containsString:@"billing"]) return SGClaudeHoldBilling;
    if (status == 403 || [type isEqualToString:@"permission_error"]) return SGClaudeHoldModel;
    if (status == 429 || status == 529 || [type isEqualToString:@"rate_limit_error"] || [type isEqualToString:@"overloaded_error"])
        return SGClaudeHoldBusy;
    return SGClaudeHoldNone;
}

// Holds Claude after an answer like that, once per hold in the log, and tells the sheet and settings.
static void hold(SGClaudeHold kind, const SGMixDJModel *model, NSString *key, NSTimeInterval retryAfter) {
    if (kind == SGClaudeHoldNone) return;
    // A model the key may not use: that model alone, for an hour (or until another key), beside any other hold. Asked
    // again only then, so a 403 is one request an hour, whichever job asked and whatever model is chosen meanwhile.
    if (kind == SGClaudeHoldModel) {
        NSUInteger hash = keyHash(key ?: @"");
        if (!sg_modelHolds || hash != sg_modelHoldKey) sg_modelHolds = [NSMutableDictionary dictionary];
        sg_modelHoldKey = hash;
        BOOL fresh = !sg_modelHolds[model->model];
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:kCreditsHold];
        sg_modelHolds[model->model] = until;
        if (fresh) {
            BOOL chosen = model == chosenModel();
            SGMixDJNote([NSString stringWithFormat:@"Claude: the key may not use %@; it is not asked until %@ or another key is added. %@",
                         model->name, clockText(until), chosen ? @"The DJ carries on with its own picks, sets, lines and vibes."
                                                               : @"Transitions and the DJ of a mood are the DJ's own meanwhile."]);
        }
        [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
        NSString *held = model->model;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kCreditsHold + 0.5) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            modelHeld(held);
        });
        return;
    }
    NSTimeInterval wait = kCreditsHold;
    if (kind == SGClaudeHoldBusy) {
        wait = retryAfter > 0 ? MIN(MAX(retryAfter, 5), kBusyMost) : MIN(kBusyFirst * pow(2, sg_busyStreak), kBusyMost);
        sg_busyStreak++;
    }
    // A longer hold already on stays (a busy answer from a request sent before credits ran out).
    if (currentHold() != SGClaudeHoldNone && sg_hold != SGClaudeHoldBusy && kind == SGClaudeHoldBusy) return;
    BOOL fresh = sg_hold != kind;
    sg_hold = kind;
    sg_holdUntil = [NSDate dateWithTimeIntervalSinceNow:wait];
    sg_holdKey = keyHash(key ?: @"");
    if (fresh) {
        NSString *what = kind == SGClaudeHoldKey ? @"Anthropic did not accept the key; no requests until it is changed"
                       : kind == SGClaudeHoldBusy ? [NSString stringWithFormat:@"rate limited or overloaded; no requests for %.0f s", wait]
                       : [NSString stringWithFormat:@"%@; no requests until %@", kind == SGClaudeHoldCredits ? @"out of credits" : @"a billing problem",
                                                    clockText(sg_holdUntil)];
        SGMixDJNote([NSString stringWithFormat:@"Claude: %@. The DJ carries on with its own picks, sets, lines and vibes.", what]);
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
    // The sheet and settings hear of its end too (currentHold clears it and says so). The key hold ends with the key.
    if (kind != SGClaudeHoldKey) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wait + 0.5) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            currentHold();
        });
    }
}

static NSString *cleanLine(id said) {
    NSString *line = [said isKindOfClass:NSString.class] ? [said stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
    if (line.length > 140) line = [[line substringToIndex:137] stringByAppendingString:@"…"];
    return line.length ? line : nil;
}

// The answer's JSON (the text blocks joined), or nil and why not. Main queue. `effort` is low for everything but a
// transition, whose numbers take some working out.
static void send(const SGMixDJModel *model, NSString *system, NSDictionary *schema, NSString *prompt, NSString *key, BOOL fallback,
                 NSString *effort, void (^done)(NSDictionary *answer, NSString *error)) {
    // Held (out of credits, the key not accepted, busy, this model not allowed): no request, the caller's own path at once.
    if (heldFor(model)) {
        NSString *problem = SGMixDJClaudeProblem();
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, [kNotAsked stringByAppendingString:problem ?: @"Claude is held"]); });
        return;
    }
    [[NSURLSession.sharedSession dataTaskWithRequest:request(model, system, schema, prompt, key, fallback, effort) completionHandler:^(NSData *data, NSURLResponse *response, NSError *failure) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id reply = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *says = errorText(reply), *type = errorType(reply);
        // A server or an account that does not take the fallback parameter: asked again without it.
        if (status == 400 && fallback && [says localizedCaseInsensitiveContainsString:@"fallback"]) {
            dispatch_async(dispatch_get_main_queue(), ^{ send(model, system, schema, prompt, key, NO, effort, done); });
            return;
        }
        SGClaudeHold kind = status == 200 ? SGClaudeHoldNone : holdFor(status, type, says);
        NSString *retryHeader = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"retry-after"] : nil;
        NSTimeInterval retryAfter = [retryHeader isKindOfClass:NSString.class] ? retryHeader.doubleValue : 0;
        NSDictionary *answer;
        NSString *why;
        if (status != 200 || ![reply isKindOfClass:NSDictionary.class]) {
            why = failure ? failure.localizedDescription : [NSString stringWithFormat:@"status %ld%@", (long)status, says ? [@": " stringByAppendingString:says] : @""];
        } else if ([reply[@"stop_reason"] isEqual:@"refusal"]) {
            why = @"Claude declined";
        } else if ([reply[@"stop_reason"] isEqual:@"max_tokens"]) {
            why = @"the answer was cut off";
        } else {
            NSMutableString *text = [NSMutableString string];
            id blocks = reply[@"content"];
            for (id block in [blocks isKindOfClass:NSArray.class] ? blocks : @[]) {
                if ([block isKindOfClass:NSDictionary.class] && [block[@"type"] isEqual:@"text"] && [block[@"text"] isKindOfClass:NSString.class])
                    [text appendString:block[@"text"]];
            }
            id parsed = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] ?: NSData.data options:0 error:nil];
            if ([parsed isKindOfClass:NSDictionary.class]) answer = parsed;
            else why = [NSString stringWithFormat:@"an answer that is not JSON: %@", text.length > 120 ? [text substringToIndex:120] : text];
            id usage = reply[@"usage"];
            if ([usage isKindOfClass:NSDictionary.class])
                SGMixDJNote([NSString stringWithFormat:@"Claude (%@): %@ tokens in, %@ out", reply[@"model"], usage[@"input_tokens"], usage[@"output_tokens"]]);
        }
        // The answer that holds Claude fails as a held request does: the hold says it, once, and a caller's own lockout
        // for failures (sets for ten minutes) is not for a hold.
        if (kind != SGClaudeHoldNone && why) why = [kHeldBy stringByAppendingString:why];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (status == 200) sg_busyStreak = 0;
            hold(kind, model, key, retryAfter);
            done(answer, why);
        });
    }] resume];
}

BOOL SGMixDJPlansSets(void) {
    return chosenModel()->sets;
}

#pragma mark - the brain

static NSString *const kOnDevice = @"Apple Intelligence";
// How long the iPhone's model has to answer before Claude (or the DJ's own) is asked instead, and how long it is left
// alone after it declined, was too long or was limited.
static const NSTimeInterval kDeviceWait = 20, kDeviceSkip = 600;

NSArray<NSString *> *SGMixDJBrainChoices(void) {
    return @[@"Automatic", @"On iPhone", @"Claude"];
}

SGMixDJBrain SGMixDJBrainSetting(void) {
    NSInteger index = SGInt(SGKeyMixDJBrain, SGMixDJBrainAutomatic);
    return index >= SGMixDJBrainAutomatic && index <= SGMixDJBrainClaude ? (SGMixDJBrain)index : SGMixDJBrainAutomatic;
}

NSString *SGMixDJOnDeviceUnavailable(void) {
    return SGMixDJOnDevice.unavailableReason;
}

BOOL SGMixDJHasBrain(void) {
    SGMixDJBrain brain = SGMixDJBrainSetting();
    BOOL device = brain != SGMixDJBrainClaude && !SGMixDJOnDeviceUnavailable();
    // On iPhone never asks Claude, so a key alone is no brain there.
    if (brain == SGMixDJBrainDevice) return device;
    return SGMixDJHasKey() || device;
}

void SGMixDJPrewarmBrain(void) {
    if (SGMixDJBrainSetting() != SGMixDJBrainClaude) [SGMixDJOnDevice prewarm];
}

// After the iPhone's model declined, was too long or was limited, it is left alone for a while. Main.
static NSDate *sg_deviceSkipUntil;
static NSString *sg_deviceSkipWhy;

// Why the iPhone's model is not asked now, or nil to ask it.
static NSString *deviceHeld(void) {
    if (SGMixDJBrainSetting() == SGMixDJBrainClaude) return @"the brain is set to Claude";
    NSString *reason = SGMixDJOnDeviceUnavailable();
    if (reason) return reason;
    NSTimeInterval left = sg_deviceSkipUntil.timeIntervalSinceNow;
    if (left > 0) return [NSString stringWithFormat:@"left alone %.0f more min after: %@", ceil(left / 60), sg_deviceSkipWhy];
    return nil;
}

NSString *SGMixDJPickBrainName(void) {
    return deviceHeld() && SGMixDJHasKey() && SGMixDJBrainSetting() != SGMixDJBrainDevice ? SGMixDJModelName() : kOnDevice;
}

// One request routed by the brain setting: to the iPhone's model first unless the setting is Claude or it cannot answer
// now, then to Claude `model` (with a key, unless the setting is On iPhone). The iPhone's answer must pass `check`
// (nil when it will do, else why not) as well as the caller's own checks, which Claude's answer meets alone. `done` gets
// the answer and who gave it (kOnDevice or the model's name), or nil and why not. `what` names the call in the log. Main.
static void ask(NSString *what, const SGMixDJModel *model, NSString *system, NSDictionary *schema, NSString *deviceSystem,
                NSDictionary *deviceSchema, NSInteger deviceTokens, NSString *prompt, BOOL fallback,
                NSString *(^check)(NSDictionary *answer), void (^done)(NSDictionary *answer, NSString *brain, NSString *error)) {
    SGMixDJBrain brain = SGMixDJBrainSetting();
    NSString *key = brain == SGMixDJBrainDevice ? nil : storedKey();
    // Claude, after the iPhone's model when `after` says why it gave way.
    void (^claude)(NSString *after) = ^(NSString *after) {
        if (!key) {
            NSString *why = brain == SGMixDJBrainDevice ? (after ?: @"no answer on the iPhone")
                                                    : after ? [after stringByAppendingString:@"; no Claude key"] : @"no key";
            SGMixDJNote([NSString stringWithFormat:@"%@: no brain answered (%@)", what, why]);
            done(nil, nil, why);
            return;
        }
        if (after) SGMixDJNote([NSString stringWithFormat:@"%@: %@ asked instead (%@)", what, model->name, after]);
        send(model, system, schema, prompt, key, fallback, @"low", ^(NSDictionary *answer, NSString *error) {
            SGMixDJNote([NSString stringWithFormat:@"%@: %@ %@", what, model->name, answer ? @"answered" : [NSString stringWithFormat:@"failed (%@)", error]]);
            done(answer, model->name, error);
        });
    };
    NSString *held = deviceHeld();
    if (held) {
        claude(brain == SGMixDJBrainClaude ? nil : [@"Apple Intelligence: " stringByAppendingString:held]);
        return;
    }
    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    __block BOOL over = NO;
    void (^answered)(NSDictionary *, NSString *) = ^(NSDictionary *answer, NSString *error) {
        if (over) return;
        over = YES;
        NSString *why = error ?: answer ? check(answer) : @"failed: no answer";
        double took = CFAbsoluteTimeGetCurrent() - started;
        if (!why) {
            SGMixDJNote([NSString stringWithFormat:@"%@: Apple Intelligence answered in %.1f s", what, took]);
            done(answer, kOnDevice, nil);
            return;
        }
        if ([why hasPrefix:@"declined"] || [why hasPrefix:@"too long"] || [why hasPrefix:@"rate limited"]) {
            sg_deviceSkipUntil = [NSDate dateWithTimeIntervalSinceNow:kDeviceSkip];
            sg_deviceSkipWhy = why;
            SGMixDJNote([NSString stringWithFormat:@"Apple Intelligence %@; it is left alone for %.0f minutes", why, kDeviceSkip / 60]);
        }
        claude([NSString stringWithFormat:@"Apple Intelligence after %.1f s: %@", took, why]);
    };
    [SGMixDJOnDevice respondWithInstructions:deviceSystem prompt:prompt schema:deviceSchema maxTokens:deviceTokens done:answered];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDeviceWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        answered(nil, [NSString stringWithFormat:@"timed out: no answer in %.0f s", kDeviceWait]);
    });
}

static NSString *trimmedString(id text) {
    return [text isKindOfClass:NSString.class] ? [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
}

// A title as a line might say it: without "(feat. …)", "[Live]" or " - Remastered".
static NSString *coreTitle(NSString *title) {
    NSString *core = [title stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[].*$" withString:@"" options:NSRegularExpressionSearch
                                                           range:NSMakeRange(0, title.length)];
    NSRange dash = [core rangeOfString:@" - "];
    if (dash.location != NSNotFound) core = [core substringToIndex:dash.location];
    return [core stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// Whether `line` says `title` as words of its own.
static BOOL says(NSString *line, NSString *title) {
    NSString *core = coreTitle(title ?: @"");
    if (core.length < 3) return NO;
    NSString *pattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{N}])%@(?![\\p{L}\\p{N}])", [NSRegularExpression escapedPatternForString:core]];
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    return [expression firstMatchInString:line options:0 range:NSMakeRange(0, line.length)] != nil;
}

#pragma mark - Echo playlist chat

void SGMixDJAskPlaylist(NSArray<NSString *> *messages, NSDictionary *previous, void (^done)(NSDictionary *draft)) {
    // Only listener messages and our own previous text draft go to the selected brain.
    NSDictionary *input = @{@"requests": messages, @"previousDraft": previous ?: @{}};
    NSString *prompt = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:input options:0 error:nil]
                                             encoding:NSUTF8StringEncoding];
    NSString *system = @"You are Echo, a playlist curator. Read requests in order. Apply the newest edit to the previous "
        "draft (artist, title pairs), keeping earlier preferences and unaffected songs. Return a complete ordered playlist "
        "with a short creative name and 15 distinct real released songs, or 3 to 20 if a count is requested. "
        "Every songs entry must be a string in the form Artist | Title. Use the primary artist only and the exact "
        "release title. No numbering, links or invented songs. Match the activity, energy and slang. "
        "If they ask for bare, bares or loads of an artist, make most tracks theirs and weave in close matches. "
        "Use only that artist for an exclusive request. Name it in the language of the request. "
        "In reply, briefly describe your choices or what changed in one friendly sentence under 140 characters. "
        "Never claim you saved, verified or played any track.";
    NSDictionary *schema = @{@"type": @"object", @"additionalProperties": @NO, @"required": @[@"name", @"reply", @"songs"],
        @"properties": @{@"name": @{@"type": @"string"}, @"reply": @{@"type": @"string"}, @"songs": @{@"type": @"array", @"items": @{@"type": @"string"}}}};
    NSDictionary *device = @{@"type": @"object", @"required": schema[@"required"],
        @"properties": @{@"name": @{@"type": @"string"}, @"reply": @{@"type": @"string"},
                         @"songs": @{@"type": @"array", @"items": @{@"type": @"string"}, @"minItems": @3, @"maxItems": @20}}};
    ask(@"playlist", chosenModel(), system, schema, system, device, 850, prompt, YES,
        ^NSString *(NSDictionary *answer) { return SGEchoDraft(answer) ? nil : @"no playlist"; },
        ^(NSDictionary *answer, NSString *brain, NSString *error) { done(SGEchoDraft(answer)); });
}

#pragma mark - the pick, routed

void SGMixDJAskPick(NSString *prompt, NSArray<NSString *> *titles,
                    void (^done)(NSInteger pick, NSString *line, NSString *brain, NSString *error)) {
    NSUInteger count = titles.count;
    // The iPhone's model is held to the list, a line of its own that fits on screen and does not name the song.
    NSString *(^check)(NSDictionary *) = ^NSString *(NSDictionary *answer) {
        id number = answer[@"pick"];
        if (![number isKindOfClass:NSNumber.class] || [number integerValue] < 1 || (NSUInteger)[number integerValue] > count) return @"a pick out of the list";
        NSString *line = trimmedString(answer[@"line"]);
        if (line.length < 8) return @"no line";
        if (line.length > 110) return [NSString stringWithFormat:@"a line of %lu characters", (unsigned long)line.length];
        if (says(line, titles[[number integerValue] - 1])) return @"a line that names the song";
        return nil;
    };
    NSString *deviceSystem = [kSystem stringByAppendingString:@" Keep the line under 90 characters and never use the song's title in it."];
    ask(@"pick", chosenModel(), kSystem, pickSchema(), deviceSystem, pickSchema(), 160, prompt, YES, check,
        ^(NSDictionary *answer, NSString *brain, NSString *error) {
        id number = answer[@"pick"];
        if ([number isKindOfClass:NSNumber.class] && [number integerValue] >= 1 && (NSUInteger)[number integerValue] <= count) {
            done([number integerValue] - 1, cleanLine(answer[@"line"]), brain, nil);
            return;
        }
        done(-1, nil, brain, error ?: @"a pick out of the list");
    });
}

void SGMixDJAskClaudeSet(NSString *prompt, NSUInteger count,
                         void (^done)(NSArray<NSNumber *> *picks, NSArray<NSString *> *lines, NSString *intro, NSString *error)) {
    NSString *key = storedKey();
    if (!key) {
        done(nil, nil, nil, @"no key");
        return;
    }
    send(chosenModel(), kSetSystem, setSchema(), prompt, key, YES, @"low", ^(NSDictionary *answer, NSString *error) {
        NSMutableArray<NSNumber *> *picks = [NSMutableArray array];
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
        id songs = answer[@"songs"];
        for (id song in [songs isKindOfClass:NSArray.class] ? songs : @[]) {
            id number = [song isKindOfClass:NSDictionary.class] ? song[@"pick"] : nil;
            if (![number isKindOfClass:NSNumber.class] || [number integerValue] < 1 || (NSUInteger)[number integerValue] > count) continue;
            NSNumber *index = @([number integerValue] - 1);
            // Each candidate once: a repeat is dropped, the rest of the order kept.
            if ([seen containsObject:index]) continue;
            [seen addObject:index];
            [picks addObject:index];
            [lines addObject:cleanLine(song[@"line"]) ?: @""];
        }
        if (picks.count < 2) {
            done(nil, nil, nil, error ?: @"a set of fewer than two songs");
            return;
        }
        NSString *intro = answer[@"intro"];
        if ([intro isKindOfClass:NSString.class]) {
            intro = [intro stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (intro.length > 240) intro = nil;
        } else intro = nil;
        done(picks, lines, intro.length ? intro : nil, nil);
    });
}

void SGMixDJAskPersona(NSString *prompt, void (^done)(NSDictionary *persona, NSString *brain, NSString *error)) {
    // The iPhone's model is held to a name of a word or two, a voice, a line that fits and at least four segues it can
    // say with any song.
    NSString *(^check)(NSDictionary *) = ^NSString *(NSDictionary *answer) {
        NSString *name = trimmedString(answer[@"name"]);
        if (name.length < 2 || name.length > 18 || [name componentsSeparatedByString:@" "].count > 2 ||
            [name.lowercaseString hasPrefix:@"dj"] || [name rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound)
            return [NSString stringWithFormat:@"a name that won't do (%@)", name ?: @"none"];
        NSString *voice = trimmedString(answer[@"voice"]).lowercaseString;
        if (![voice isEqualToString:@"female"] && ![voice isEqualToString:@"male"]) return @"no voice";
        NSString *line = trimmedString(answer[@"line"]);
        if (line.length < 10 || line.length > 200) return @"no mood line that fits";
        NSUInteger usable = 0;
        id segues = answer[@"segues"];
        for (id segue in [segues isKindOfClass:NSArray.class] ? segues : @[]) {
            NSString *said = trimmedString(segue);
            if (said.length >= 4 && said.length <= 70 && [said rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location == NSNotFound) usable++;
        }
        if (usable < 4) return @"too few segues";
        return nil;
    };
    // Eight segues exactly, held by the schema on the iPhone (Claude is told in words).
    NSMutableDictionary *deviceSchema = [personaSchema() mutableCopy];
    NSMutableDictionary *properties = [deviceSchema[@"properties"] mutableCopy];
    properties[@"segues"] = @{@"type": @"array", @"items": @{@"type": @"string"}, @"minItems": @8, @"maxItems": @8};
    deviceSchema[@"properties"] = properties;
    const SGMixDJModel *haiku = &kModels[kModelCount - 1];
    ask(@"the DJ of the mood", haiku, kPersonaSystem, personaSchema(), kPersonaSystem, deviceSchema, 480, prompt, NO, check,
        ^(NSDictionary *answer, NSString *brain, NSString *error) {
        id line = answer[@"line"];
        if ([line isKindOfClass:NSString.class] && [line length] > 240) {
            NSMutableDictionary *held = [answer mutableCopy];
            [held removeObjectForKey:@"line"];
            answer = held;
        }
        // The iPhone's model may say Female; the voice reads only the lowercase words.
        if ([answer[@"voice"] isKindOfClass:NSString.class]) {
            NSMutableDictionary *lowered = [answer mutableCopy];
            lowered[@"voice"] = [trimmedString(answer[@"voice"]) lowercaseString];
            answer = lowered;
        }
        done(answer, brain, error);
    });
}

// A second from the answer: -1 (AutoMix's own) unless it is a finite number from 0 (past 0 for an exit).
static double secondsOf(id value, BOOL exit) {
    if (![value isKindOfClass:NSNumber.class]) return -1;
    double second = [value doubleValue];
    return isfinite(second) && (exit ? second > 0 : second >= 0) ? second : -1;
}

// A name's value in its list (its index), 0 (AutoMix's own) for anything else.
static int choiceOf(id value, NSArray<NSString *> *names) {
    NSUInteger index = [value isKindOfClass:NSString.class] ? [names indexOfObject:value] : NSNotFound;
    return index == NSNotFound ? 0 : (int)index;
}

void SGMixDJAskClaudeTransition(NSString *prompt, void (^done)(SGAutoMixPair pair, NSString *why, NSString *error)) {
    NSString *key = storedKey();
    if (!key) {
        done(SGAutoMixPairAutomatic(), nil, @"no key");
        return;
    }
    const SGMixDJModel *haiku = &kModels[kModelCount - 1];
    send(haiku, kTransitionSystem, transitionSchema(), prompt, key, NO, @"medium", ^(NSDictionary *answer, NSString *error) {
        if (!answer) {
            done(SGAutoMixPairAutomatic(), nil, error ?: @"no answer");
            return;
        }
        SGAutoMixPair pair = {secondsOf(answer[@"exit"], YES), secondsOf(answer[@"entry"], NO), choiceOf(answer[@"volume"], volumeNames()),
                              choiceOf(answer[@"eq"], eqNames()), choiceOf(answer[@"effect"], effectNames())};
        done(pair, cleanLine(answer[@"why"]), nil);
    });
}

static NSString *trimmed(id text, NSUInteger longest) {
    if (![text isKindOfClass:NSString.class]) return nil;
    NSMutableCharacterSet *around = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
    [around addCharactersInString:@"\"'“”‘’.!"];
    NSString *clean = [text stringByTrimmingCharactersInSet:around];
    if (clean.length > longest) clean = [clean substringToIndex:[clean rangeOfComposedCharacterSequenceAtIndex:longest].location];
    return clean.length ? clean : nil;
}

void SGMixDJAskClaudeVibes(NSString *prompt, NSUInteger count, void (^done)(NSArray<NSDictionary *> *vibes, NSString *error)) {
    NSString *key = storedKey();
    if (!key) {
        done(nil, @"no key");
        return;
    }
    send(chosenModel(), kVibesSystem, vibesSchema(), prompt, key, YES, @"low", ^(NSDictionary *answer, NSString *error) {
        NSMutableArray<NSDictionary *> *vibes = [NSMutableArray array];
        NSMutableSet<NSNumber *> *used = [NSMutableSet set];
        id list = answer[@"vibes"];
        for (id vibe in [list isKindOfClass:NSArray.class] ? list : @[]) {
            if (![vibe isKindOfClass:NSDictionary.class] || vibes.count >= 6) continue;
            NSString *name = trimmed(vibe[@"name"], 40);
            if (!name) continue;
            NSMutableArray<NSNumber *> *seeds = [NSMutableArray array];
            id numbers = vibe[@"seeds"];
            for (id number in [numbers isKindOfClass:NSArray.class] ? numbers : @[]) {
                if (![number isKindOfClass:NSNumber.class] || [number integerValue] < 1 || (NSUInteger)[number integerValue] > count) continue;
                NSNumber *index = @([number integerValue] - 1);
                // A song in two vibes stays with the first.
                if ([used containsObject:index] || seeds.count >= 8) continue;
                [used addObject:index];
                [seeds addObject:index];
            }
            if (!seeds.count) continue;
            [vibes addObject:@{@"name": name, @"detail": trimmed(vibe[@"detail"], 48) ?: @"", @"seeds": seeds}];
        }
        done(vibes.count ? vibes : nil, vibes.count ? nil : (error ?: @"no vibes in the answer"));
    });
}
