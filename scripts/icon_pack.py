"""Choose Home Screen alternates, then scale and register them before signing."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1] / "icons"
LIMIT = 8 * 1024 * 1024
MAX_ICONS = 128


def entries(pack):
    """Read only PNG members. Never extract an archive path to the filesystem."""
    if pack.is_dir():
        for path in sorted(pack.rglob("*")):
            if path.is_symlink() or not path.is_file() or path.suffix.lower() != ".png":
                continue
            if not path.resolve().is_relative_to(pack.resolve()):
                raise ValueError("Icon outside pack")
            with path.open("rb") as src:
                yield path.name, src.read(LIMIT + 1)
    else:
        with zipfile.ZipFile(pack) as archive:
            for info in sorted(archive.infolist(), key=lambda item: item.filename):
                path = Path(info.filename.replace("\\", "/"))
                if info.is_dir() or path.suffix.lower() != ".png" or "__MACOSX" in path.parts or path.name.startswith("._"):
                    continue
                if path.is_absolute() or ".." in path.parts or ":" in info.filename:
                    raise ValueError("Unexpected icon path in archive")
                with archive.open(info) as src:
                    yield path.name, src.read(LIMIT + 1)


def select_icons(root, pack, primary, staging):
    excluded = root / "omit.txt"
    omit = set()
    if excluded.exists():
        for line in excluded.read_text(encoding="utf-8-sig").splitlines():
            name = line.partition("#")[0].strip()
            if name:
                omit.add(name.removesuffix(".png").casefold())
    # Keep existing alternate IDs (and thus iOS selections) stable. New artwork
    # uses a namespaced ID carrying the collection and its short display name.
    builtins = [(path.stem, path) for path in sorted(root.glob("*.png"))]
    for path in sorted((root / "Collections").glob("*/*.png")):
        group = path.parent.name
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", group):
            raise ValueError(f"Invalid icon collection: {group}")
        builtins.append((f"SGIcon_{group}_{path.stem}", path))
    unknown = omit - {"*"} - {name.casefold() for name, path in builtins}
    if unknown:
        raise ValueError("Unknown icons in omit.txt: " + ", ".join(sorted(unknown)))
    icons = {}
    seen = set()
    if primary and primary.is_file():
        seen.add(hashlib.sha256(primary.read_bytes()).digest())
    names = set()
    for name, path in builtins:
        if "*" in omit or name.casefold() in omit:
            continue
        if not re.fullmatch(r"[a-zA-Z0-9_-]+", path.stem):
            raise ValueError(f"Rename {path.name} or put it in Custom/")
        if name.casefold() in names:
            raise ValueError(f"Duplicate icon identifier: {name}")
        names.add(name.casefold())
        digest = hashlib.sha256(path.read_bytes()).digest()
        if digest not in seen:
            icons[name] = path
            seen.add(digest)

    if pack is None:
        packs = [p for p in (root / "Custom", root / "Custom.zip") if p.exists()]
        if len(packs) > 1:
            raise ValueError("Use either icons/Custom or icons/Custom.zip")
        pack = packs[0] if packs else None
    if pack is not None:
        total = count = 0
        for name, data in entries(pack):
            count += 1
            total += len(data)
            if count > MAX_ICONS or len(data) > LIMIT or total > 128 * 1024 * 1024:
                raise ValueError("Pack limit is 128 PNGs, 8 MiB each, 128 MiB total")
            if len(data) < 45 or not data.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR") or not data.endswith(b"IEND\xaeB\x60\x82"):
                raise ValueError(f"Invalid PNG: {name}")
            w, h = struct.unpack(">II", data[16:24])
            if w != h or not 180 <= w <= 4096:
                raise ValueError(f"Expected a square icon from 180 to 4096 pixels: {name}")
            digest = hashlib.sha256(data).digest()
            if digest in seen:
                continue
            seen.add(digest)
            stem = re.sub(r"[^a-zA-Z0-9-]+", "_", Path(name).stem).strip("_")[:72] or "Icon"
            base = key = "Custom_" + stem
            index = 1
            while key.casefold() in names:
                index += 1
                key = f"{base}_{index}"
            names.add(key.casefold())
            icons[key] = staging / (key + ".png")
            icons[key].write_bytes(data)
        if not count:
            raise ValueError("No PNGs in the selected pack")
    return icons, "*" in omit


def install(app, icons, replace):
    def scale(pair):
        name, path = pair
        for pixels, suffix in (("120", "@2x"), ("180", "@3x"), ("152", "@2x~ipad")):
            subprocess.run(["sips", "-s", "format", "png", "-z", pixels, pixels,
                            str(path), "--out", str(app / f"{name}{suffix}.png")],
                           stdout=subprocess.DEVNULL, check=True)

    with ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(scale, icons.items()))
    plist = app / "Info.plist"
    raw = plist.read_bytes()
    data = plistlib.loads(raw)
    for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
        section = data.get(key)
        if not isinstance(section, dict):
            continue
        alternates = section.get("CFBundleAlternateIcons")
        if replace or not isinstance(alternates, dict):
            alternates = {}
        for name in icons:
            alternates[name] = {"CFBundleIconFiles": [name]}
        if alternates:
            section["CFBundleAlternateIcons"] = alternates
        else:
            section.pop("CFBundleAlternateIcons", None)
    fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist00") else plistlib.FMT_XML
    plist.write_bytes(plistlib.dumps(data, fmt=fmt))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pack", type=Path, default=os.environ.get("SPOTIFIX_ICON_PACK") or None)
    parser.add_argument("--primary", type=Path)
    parser.add_argument("--app", type=Path)
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as tmp:
            selected, replace = select_icons(ROOT, args.pack, args.primary, Path(tmp))
            print(f"{len(selected)} alternate icons:", ", ".join(selected))
            if args.app:
                install(args.app, selected, replace)
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        parser.error(str(error))
