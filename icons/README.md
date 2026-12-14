# Alternate icons

In **Spotifix → Appearance**, tap **Edit**, then tap designs to show or hide them.
Tap **Done** to return to the picker. This only changes the gallery on your device.
Default and the active icon remain available.

## Choose your own gallery

Before building, put your square PNGs in `icons/Custom/` **or** put the ZIP in
`icons/Custom.zip`. Subfolders and spaces in filenames are fine. Remove PNGs to shrink the
pack. For a local build you can instead point `SPOTIFIX_ICON_PACK` at a folder or ZIP outside
this checkout. Only include artwork you can share when building from a public fork.

To trim the included designs, put the built-in filenames you want to skip in
[`omit.txt`](omit.txt), one per line. For a complete replacement put just `*` on a line.
The primary icon always remains available as **Default**. Keep the violet globe source file
in place for the extension even if you leave it out of the gallery.

Run `python3 scripts/icon_pack.py --primary icons/Disco_Violet.png` from the project root
to check the list before building. An optional `--pack PATH` previews a different set.
Use opaque 1024 × 1024 PNGs for best results. The importer accepts up to 128 square PNGs
(180–4096 pixels, 8 MiB per file, 128 MiB total). It skips byte-identical copies and numbers
colliding names. The macOS build decodes and scales the files. Install the new build, then
choose an icon in **Spotifix → Appearance**. iOS requires alternate icons in the signed app,
so changing the available files requires another build.

## Included designs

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
