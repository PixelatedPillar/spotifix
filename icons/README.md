# Alternate icons

Each `NAME.png` here becomes an app icon that Appearance offers in its icon gallery. Both the IPA and tweaked
simulator builds run `scripts/add-icons.sh` to scale it for iPhone and iPad and add it to Spotify's `Info.plist`.
The release uses the violet mirror globe in `Disco_Violet.png` for the Home Screen, settings and Safari extension.
The gallery shows the primary icon once as Default. Choose Disco Violet if your build has a different primary icon.

- Square, 1024 × 1024, no transparency.
- Names use letters, digits, underscores and hyphens. The gallery hides the Spotifix_ prefix and
  displays underscores as spaces.

Garnet, Orbit, Relay and Tide use the same three curves with a red glass finish, a violet metal
finish, stacked prints on cream and a fluted blue lens respectively. Regenerate just these four
from the repository root with the following command.

    python icons/source/make_icons.py icons Spotifix_Garnet Spotifix_Orbit Spotifix_Relay Spotifix_Tide

The generator uses Pillow and NumPy for every icon except the 20th Anniversary artwork and
the Spotify_* variants. The Disco colours use the anniversary globe as their source.

    python icons/source/make_icons.py icons              # all generated icons
    python icons/source/make_icons.py icons Neon Chrome  # individual designs
