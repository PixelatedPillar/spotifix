#import "BulkSession.h"
#import "Core/SGLocalize.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/AIServicesInternal.h"

NSUInteger SGRBulkCredentialGeneration(SGRAutoTranslator provider) {
    switch (provider) {
        case SGRAutoTranslatorDeepL: return SGDeepLCredentialGeneration();
        case SGRAutoTranslatorGemini: return SGLyricsCredentialGeneration(SGLyricsAIGemini);
        case SGRAutoTranslatorClaude: return SGLyricsCredentialGeneration(SGLyricsAIClaude);
        case SGRAutoTranslatorOpenAI: return SGLyricsCredentialGeneration(SGLyricsAIOpenAI);
        default: return 0;
    }
}

void SGRBulkTranslate(SGRBulkSession *session, NSArray<SGKaraokeLine *> *copies, void (^done)(BOOL)) {
    NSString *track = session.track.trackID, *language = session.language;
    SGTranslationTransport transport = ^(NSURLRequest *request, BOOL (^allowed)(void), SGTranslationReply receive) {
        if (![session settingsCurrent]) return;
        if (!allowed()) { [session settingsChanged]; return; }
        [session send:request translating:YES done:receive];
    };
    SGLyricsTranslated complete = ^(NSArray *answer, NSString *error) {
        if (![session settingsCurrent]) return;
        if ([error isEqual:SGLyricsKeyChangedProblem()]) { [session settingsChanged]; return; }
        if (SGRTranslationFailureOf(error) == SGRAutoTranslationFailureAuthentication) {
            [session stop:error];
            return;
        }
        if ([error isEqual:@"retrine.translation.languagesMissing"]) {
            [session stop:SGL(@"settings.translation.download.message", @"Download the song's language and your translation language in Settings > Apps > Translate > Languages, then try again.")];
            return;
        }
        if (error || answer.count != copies.count || !SGRTakeTranslations(answer, copies)) { done(NO); return; }
        SGLyricsSaveTranslationWithCompletion(track, language, copies, ^(BOOL durable, NSError *failure) {
            if (!session.active) return;
            if (!durable) {
                [session stop:SGL(@"bulk.storage", @"Could not save the translation. Check free space and retry unsaved results in Saved Translations.")];
                return;
            }
            done(YES);
        });
        SGRTranslationChanged(track, language, kTranslationLines);
    };
    switch (session.provider) {
        case SGRAutoTranslatorGoogle: SGGoogleTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorBing: SGBingTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorDeepL: SGDeepLTranslateLyrics(nil, copies, language, transport, complete); break;
        case SGRAutoTranslatorGemini: SGGeminiTranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        case SGRAutoTranslatorClaude: SGClaudeTranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        case SGRAutoTranslatorOpenAI: SGOpenAITranslateLyrics(nil, copies, language, SGLyricsReplyIndexed, transport, complete); break;
        default:
            SGRTranslateUsing(session.provider, copies, track, language, YES, ^(NSArray *partial, NSString *problem) {}, complete);
            break;
    }
}
