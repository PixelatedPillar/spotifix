#!/usr/bin/env python3
"""Export Spotifix's app changes against a local, pristine Retrine release ZIP."""

import argparse
from pathlib import Path, PurePosixPath
import re
import subprocess
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
TAG = "v1.0.4-beta.2"
COMMIT = b"d5bc710a700b8ae15cde7f9e3aa5502470cb84e6"
PREFIX = "Retrine-" + TAG[1:] + "/"
BUNDLE = "tweak/layout/Library/Application Support/Retrine.bundle/"
APP = "tweak/Sources/"
SHARED = {
    "AlbumQueue", "AnimatedArtwork", "AppIcon", "ArtworkManager", "AudioEffects",
    "AutoMix", "ContextMenu", "Flags", "FolderPhoto", "Haptics", "HeadGestures",
    "ListeningStats", "LiveActivity", "LocalFiles", "LockScreenLyrics", "Lossless",
    "LyricsPiP", "LyricsSources", "LyricsTranslation", "MixDJ", "Player",
    "ShaderPort", "Sing", "SponsorBlock",
}
SUPPORT = {
    "tweak/Makefile", "tweak/control", "spotifix-version.txt", "spotifix-changelog.md",
    "scripts/add-icons.sh", "scripts/icon_pack.py", "scripts/build-extension.sh",
    "scripts/strings-allow.txt", "icons/omit.txt",
}


def app_path(name):
    path = PurePosixPath(name)
    if path.is_absolute() or ".." in path.parts or "\\" in name or ":" in name:
        return False
    if name.startswith(APP):
        if path.suffix not in {".m", ".h", ".inc", ".swift", ".x"} or len(path.parts) < 4:
            return False
        if path.parts[2] == "Shared":
            return path.parts[3] in SHARED or name == APP + "Shared/Lyrics/KaraokeSource.x"
        return path.parts[2] in {"App", "Core", "Native", "Redesigned", "Settings"}
    if name.startswith(BUNDLE):
        relative = name[len(BUNDLE):]
        return (relative.startswith(("ChromaShaders/", "CinemaCards/", "SpotifixLyrics/", "ArtistMarks/"))
                and path.suffix in {".jpg", ".png", ".webp", ".json"}) or bool(
                    re.fullmatch(r"[\w-]+\.lproj/Localizable\.strings", relative))
    if name.startswith("extension/"):
        return path.suffix in {".m", ".swift", ".strings", ".plist", ".json"}
    return name in SUPPORT or (name.startswith("icons/") and path.suffix == ".png")


def require_release(archive):
    if archive.comment != COMMIT or archive.read(PREFIX + "version.txt").strip() != TAG[1:].encode():
        raise ValueError(f"Expected the GitHub source ZIP for Retrine {TAG}")


def localized(base, translated):
    """Preserve the release's companion rows in the app's shared string table."""
    def rows(data):
        for line in data.splitlines():
            match = re.match(rb'^"([^"]+)" = ', line)
            if match:
                yield match[1], line

    entries = dict(rows(translated))
    for key in list(entries):
        if b"pixie" in key.split(b"."):
            del entries[key]
    for key, line in rows(base):
        if b"pixie" in key.split(b"."):
            entries[key] = line
    lines = [translated.splitlines()[0], b""]
    group = None
    for key, line in sorted(entries.items()):
        current = key.split(b".")[:2]
        if group and current != group:
            lines.append(b"")
        group = current
        lines.append(line)
    return b"\n".join(lines) + b"\n"


def export(archive, output):
    require_release(archive)
    files = set(archive.namelist())
    index = subprocess.check_output(["git", "ls-files", "--stage", "-z"], cwd=ROOT)
    changed = {}
    for item in index.rstrip(b"\0").split(b"\0"):
        meta, raw = item.split(b"\t", 1)
        name = raw.decode("utf-8")
        if not app_path(name):
            continue
        mode, _, stage = meta.split()
        source = ROOT / name
        if stage != b"0" or source.is_symlink() or not source.resolve().is_relative_to(ROOT):
            raise ValueError(f"Unexpected source path {name}")
        data = source.read_bytes()
        if source.suffix not in {".png", ".jpg", ".webp"}:
            data = data.replace(b"\r\n", b"\n")
        original = archive.read(PREFIX + name) if PREFIX + name in files else None
        if name.startswith(BUNDLE) and name.endswith("/Localizable.strings"):
            fallback = original or archive.read(PREFIX + BUNDLE + "en.lproj/Localizable.strings")
            data = localized(fallback, data)
        if data != original:
            changed[name] = (int(mode, 8), data)
    with ZipFile(output, "x", compression=ZIP_DEFLATED) as result:
        result.comment = b"Spotifix app layer for Retrine " + TAG.encode()
        for name, (mode, data) in sorted(changed.items()):
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = mode << 16
            result.writestr(entry, data, compress_type=ZIP_DEFLATED)
    return len(changed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("retrine_zip", type=Path)
    parser.add_argument("output_zip", type=Path)
    args = parser.parse_args()
    with ZipFile(args.retrine_zip) as release:
        print(f"Exported {export(release, args.output_zip)} Spotifix files to {args.output_zip}")
