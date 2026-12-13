// Spotifix's own look: the fixed colors and display type of the mod's own surfaces (the root page's header, the DJ,
// AutoMix, the notices they send). These are not the accent the listener picks (SGGreen / SGRAccent), which keeps
// coloring switches, sliders and Spotify's screens; they are what makes a Spotifix surface read as Spotifix
// whatever accent is chosen.
//
// The rules they go with (the design is in the repo's history: "Mirrorball"):
// - The mirror ball is the only ornament. Around it: true black, the plain settings cards, no gradient washes, no
//   glows, no rims.
// - Light comes from the ball. Its flecks (Core/SGBrandLight.h) show only round a lit ball, on the root page's
//   header while the DJ or AutoMix is on. Off, there are none, so the decoration says something.
// - Names are set wide (SGBrandDisplayFont: Spotifix, DJ, AutoMix). Every other word is the page's ordinary face in
//   sentence case: no capitals for labels, no dots joining phrases, no arrows on buttons.
//
// Contrast (WCAG) on black / the settings card #1C1C1E / dark glass: ultraviolet is a FILL only (3.7 on black, so
// never text; white ink on it is 5.7); lilac is the text and mark color (8.7 / 7.0 / 5.8); spot 10.0 / 8.1 / 6.7;
// mirror 16.6 / 13.5 / 11.0.
#import <UIKit/UIKit.h>

// The colors are constants and safe on any thread.
UIColor *SGBrandUltraviolet(void); // #7C3AED: filled buttons and tiles. White ink on it. Never text.
UIColor *SGBrandLilac(void);       // #B794FF: accent text, links, small marks on dark.
UIColor *SGBrandSpot(void);        // #FF8FCB: the sparkle, warm flecks, AutoMix's progress.
UIColor *SGBrandMirror(void);      // #E9E4F5: the ball's lit facets, the brightest flecks.
UIColor *SGBrandOnAir(void);       // #FF3B5C: live states, always beside a word that says the same.

// Words and small marks in the brand's color on dark: lilac, and white while Increase Contrast is on. Read when the
// text is colored, on the main thread; a view that stays up colors itself again when that setting changes if it
// needs to follow at once.
UIColor *SGBrandAccentText(void);

// Main thread. Spotifix, DJ, AutoMix and a hero's title: SF Pro Expanded Heavy. Follows Dynamic Type through `style`
// up to 1.6 times `size`. It does not go through +systemFontOfSize:weight:, which the app font feature replaces
// (Shared/Fonts), so the brand face holds whatever app font is picked.
UIFont *SGBrandDisplayFont(CGFloat size, UIFontTextStyle style);
