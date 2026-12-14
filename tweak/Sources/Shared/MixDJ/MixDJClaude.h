// MixDJClaude.m. Haiku picks one song at a time: SGMixDJAskPick gets the index (0-based) of one of the numbered
// candidates and the line to show, or -1 and why not. Opus and Sonnet plan a set (SGMixDJPlansSets):
// SGMixDJAskClaudeSet gets the indexes of the candidates Claude chose, each with its line, or nil and why not; the DJ
// puts them in play order (MixDJ.x). Neither prompt carries the songs' popularity. Main queue.
#import <Foundation/Foundation.h>

#import "Shared/AutoMix/SGAutoMixPairs.h"

BOOL SGMixDJPlansSets(void);

// When Anthropic answers that no request will do for a while, every Claude request (pick, set, the DJ of a mood, vibes,
// transitions) stops and fails at once with "not asked: …" (SGMixDJClaudeHeldError), so each caller goes straight to the
// DJ's own path: out of credits (402, billing_error, or a 400 saying so) or a billing problem for an hour, a key it does
// not accept until the key is changed, a rate limit or overload for a short backoff. A 403 or permission_error holds only
// the model it came from, for an hour or until another key is added: choosing another model asks that one, and Haiku
// (transitions, the DJ of a mood) stays held whatever is chosen. The request whose answer starts a hold fails as held too
// ("held: …"). Each hold is logged once and posts SGMixDJChangedNotification as it starts and as it ends.
// The hold in words for the sheet and settings ("Claude is out of credits — the DJ tries again at 15:40"), nil while
// Claude is asked as usual. Only holds that change what the DJ does now: on every model, or on the chosen one. Main queue.
NSString *SGMixDJClaudeProblem(void);
// The same hold as a note under Make New Ones, saying what to do: "Claude is out of credits — try again after 15:40.",
// "Check your Claude key in DJ Settings.", "Claude is busy — try again in a moment."; nil when the chosen model is asked.
NSString *SGMixDJClaudeTryAgain(void);
// Whether requests to the chosen model (picks, sets, vibes, the DJ of a mood) are held now: a caller skips straight to
// its own path rather than wait on the failure.
BOOL SGMixDJClaudePaused(void);
// Whether transitions (Claude Haiku) are held now.
BOOL SGMixDJClaudeTransitionsPaused(void);
// The hold is a short one (busy, rate limited), not worth a note on the DJ's card.
BOOL SGMixDJClaudeBriefHold(void);
// The hold is the key not being allowed the chosen model: said on the model's row in settings, not the key's.
BOOL SGMixDJClaudeModelHold(void);
// Whether `error` is a request the hold stopped, or the one whose answer started it: the hold is said once on its own,
// so such an error is never shown.
BOOL SGMixDJClaudeHeldError(NSString *error);

// The brain (SGKeyMixDJBrain): who answers the single pick and the DJ of a mood. Automatic asks Apple Intelligence on
// the iPhone first (MixDJOnDevice.h) and Claude, with a key, when its answer fails a check, it declines, the prompt is
// too long for it or the system limits it (then it is left alone for 10 minutes); On iPhone never asks Claude for
// them, and the DJ picks songs one at a time on the iPhone rather than Claude planning sets; Claude is as before.
// Sets, vibes and transitions are Claude's alone.
typedef NS_ENUM(NSInteger, SGMixDJBrain) {
    SGMixDJBrainAutomatic,
    SGMixDJBrainDevice,
    SGMixDJBrainClaude,
};
NSArray<NSString *> *SGMixDJBrainChoices(void);   // names, in SGMixDJBrain's order
SGMixDJBrain SGMixDJBrainSetting(void);
// Why Apple Intelligence can't answer on this iPhone ("Apple Intelligence is off in Settings"), nil when it can.
NSString *SGMixDJOnDeviceUnavailable(void);
// Loads the iPhone's model ahead of the first request, unless the brain is Claude.
void SGMixDJPrewarmBrain(void);
// Who the next pick will be asked of, for the sheet's status: "Apple Intelligence" or Claude's model.
NSString *SGMixDJPickBrainName(void);

// One song of `titles.count` numbered candidates (their titles, so a line can be checked against the pick's), from the
// brain: the 0-based index and the line, and who answered ("Apple Intelligence" or Claude's model), or -1 and why not.
void SGMixDJAskPick(NSString *prompt, NSArray<NSString *> *titles,
                    void (^done)(NSInteger pick, NSString *line, NSString *brain, NSString *error));
// `intro` is what the DJ says as the set begins, nil when Claude gave none.
void SGMixDJAskClaudeSet(NSString *prompt, NSUInteger count,
                         void (^done)(NSArray<NSNumber *> *picks, NSArray<NSString *> *lines, NSString *intro, NSString *error));
// The DJ of a mood (MixDJVoice.m): {name, voice: female|male, line, segues: [what it says between songs, no song
// names]}, from the brain (Haiku whichever model picks, when it is Claude), and who answered; nil and why not.
void SGMixDJAskPersona(NSString *prompt, void (^done)(NSDictionary *persona, NSString *brain, NSString *error));
// Vibes from the listener's own listening (MixDJVibes.m), on the model chosen for the DJ: [{name, detail, seeds}], the
// seeds 0-based indexes into the `count` numbered songs, each song in one vibe at most; nil and why not.
void SGMixDJAskClaudeVibes(NSString *prompt, NSUInteger count, void (^done)(NSArray<NSDictionary *> *vibes, NSString *error));
// AutoMix's handover from the song playing into the DJ's pick (MixDJTransitions.h), from Haiku whichever model picks:
// the second the old song is left at and the one the new song is joined at (-1 for AutoMix's own; not yet on a bar or
// checked against the songs), the sound (SGAutoMixPlan.h's values, 0 for AutoMix's own, as is any name not known) and
// a short line on why, nil when it gave none. `error` is set, and the pair AutoMix's own, when there is no answer.
void SGMixDJAskClaudeTransition(NSString *prompt, void (^done)(SGAutoMixPair pair, NSString *why, NSString *error));

// Complete draft with a name and ordered [artist, title] pairs, or nil. Main queue.
void SGMixDJAskPlaylist(NSArray<NSString *> *messages, NSDictionary *previous, void (^done)(NSDictionary *draft));
