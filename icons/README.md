# Alternate icons

In **Spotifix → Appearance → App icon**, tap the collection name and choose a group.
The picker opens on the current icon’s group. The standard gallery includes 157 alternate designs
across 13 collections. **Spotifix** contains Garnet, Orbit, Relay, Ribbon and Tide.
**Default** restores the primary icon, usually Disco Violet.

Tap **Edit** to hide or restore designs on this device. You can switch collections while
editing. Even a completely hidden collection appears in Edit. The primary and active
icons stay available.

## Choose your own gallery

Before building, put your square PNGs in `icons/Custom/` **or** put the ZIP in
`icons/Custom.zip`. Subfolders and spaces in filenames are fine. Remove PNGs to shrink the
pack. For a local build you can instead point `SPOTIFIX_ICON_PACK` at a folder or ZIP outside
this checkout. Only include artwork you can share when building from a public fork.

To trim the included designs, put the built-in filenames you want to skip in
[`omit.txt`](omit.txt), one per line. For icons under `Collections/`, use the identifier shown
by the preview command below. For example, `Collections/Apple/Music_Glass.png` becomes
`SGIcon_Apple_Music_Glass`. For a complete replacement put just `*` on a line.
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

The files at the top level keep their original iOS identifiers so an update preserves
existing choices. Additional designs are grouped under [Collections](Collections).
Folder names start with a letter and contain only letters and digits. The picker shows
underscores in filenames as spaces. Choose distinct names within each collection.
Custom imports appear in **Custom**.

Both the IPA and simulator builds run `scripts/add-icons.sh` to scale images for iPhone
and iPad and register each alternate in the app’s `Info.plist`. A standard build registers
119 alternates and displays `Disco_Violet.png` once as Default.

Garnet, Orbit, Relay and Tide use the same three curves with a red glass finish, a violet metal
finish, stacked prints on cream and a fluted blue lens respectively. Regenerate just these four
from the repository root with the following command.

    python icons/source/make_icons.py icons Spotifix_Garnet Spotifix_Orbit Spotifix_Relay Spotifix_Tide

The generator uses Pillow and NumPy for the original procedural designs. It leaves the
imported collection artwork untouched. The Disco colours use the anniversary globe as their source.

    python icons/source/make_icons.py icons              # all generated icons
    python icons/source/make_icons.py icons Neon Chrome  # individual designs
