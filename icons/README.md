# Alternate icons

Each `NAME.png` here becomes an app icon that Appearance offers in its icon gallery. Both the IPA and tweaked
simulator builds run `scripts/add-icons.sh` to scale it for iPhone and iPad and add it to Spotify's `Info.plist`.
The release uses the violet mirror globe in `Disco_Violet.png` for the Home Screen, settings and Safari extension.
The gallery shows the primary icon once as Default. Choose Ribbon for the folded S, or choose Disco Violet
if your build has a different primary icon.

- Square, 1024 × 1024, no transparency.
- `NAME` is letters, digits, `_` and `-`. An `_` shows as a space in the gallery.

Every icon but `20th_Anniversary.png`, `Ribbon.png` and the `Spotify_*` variants is drawn by `source/make_icons.py` (Pillow and NumPy): the round
three-arc mark given a look of its own (Disco recolours of the 20th anniversary ball, Cartoon, Synthwave,
Neon, Pixel, Vinyl, Glass, Holo, Chrome, Galaxy, Pop Art, Midnight, Sunset, Ocean, Inverted, Mono).

    python source/make_icons.py icons                 # every icon
    python source/make_icons.py icons Cartoon Neon    # some of them
