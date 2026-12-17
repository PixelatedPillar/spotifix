#!/usr/bin/env python3
"""Check both libraries against the on-device Workshop loader, without requiring Metal."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path


TWEAK = Path(__file__).resolve().parents[2] / "tweak"
WORKSHOP = TWEAK / "CloverShaders"
CINEMA = TWEAK / "layout/Library/Application Support/Retrine.bundle/ChromaShaders"


def check(path, condition, message):
    if not condition:
        raise ValueError(f"{path.relative_to(TWEAK)}: {message}")


def validate(path, kind):
    package = json.loads(path.read_text(encoding="utf-8"))
    if kind == "LockScreen":
        style = package["style"]
        css = style["css"]
        check(path, style["engine"] == 1 and css and "<" not in css and len(css) <= 131072,
              "unsupported lock screen style")
        check(path, len(style.get("template") or "") <= 32768, "template too large")
        return style["id"]

    shader = package["shader"]
    manifest = shader["manifest"]
    expected = "lyrics" if kind == "Lyrics" else "player"
    check(path, manifest.get("kind", "player").lower() == expected, "incorrect picker")
    prefix = "chromaLine" if expected == "lyrics" else "chroma"
    for stage in ("Vertex", "Fragment"):
        check(path, prefix + stage in shader["msl"], "missing " + prefix + stage)
    slots = set()
    for image in manifest.get("images", []):
        slot, name = image["slot"], image["file"]
        check(path, slot in range(4) and slot not in slots, "invalid or repeated image slot")
        slots.add(slot)
        check(path, name and Path(name).name == name and not name.startswith("."), "invalid filename")
        asset = next((p for folder in (shader["id"], path.stem, "")
                      if (p := path.parent / folder / name).is_file()), None)
        check(path, asset, f"missing {name}")
        if image.get("hash"):
            check(path, sha256(asset.read_bytes()).hexdigest() == image["hash"], f"{name} hash mismatch")
    return shader["id"]


def main():
    seen, counts = set(), Counter()
    for root in (WORKSHOP, CINEMA):
        for path in sorted(root.rglob("*.json")):
            check(path, path.parent.parent == root, "outside the loader’s search depth")
            kind = "Cinema" if root == CINEMA else path.parent.name
            identifier = validate(path, kind)
            key = ("Player" if kind == "Cinema" else kind, identifier)
            check(path, identifier and key not in seen, "missing or duplicate identifier")
            seen.add(key)
            counts[kind] += 1
    for font in (WORKSHOP / "Fonts").rglob("*.ttf"):
        check(font, (font.parent / "OFL.txt").is_file(), "missing font licence")
        counts["Fonts"] += 1
    for kind in ("Player", "Cinema", "Lyrics", "LockScreen", "Fonts"):
        check(WORKSHOP, counts[kind], f"no {kind} entries")
        print(f"{kind} {counts[kind]}")


if __name__ == "__main__":
    main()
