import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

import spotifix_layer as layer


class FeatureLayer(unittest.TestCase):
    def test_only_app_features(self):
        for path in ("tweak/Sources/Shared/MixDJ/MixDJ.x", "tweak/Sources/Shared/AutoMix/AutoMix.x",
                     "tweak/Sources/Redesigned/Home/HomeHeadings.x", "icons/Disco_Violet.png",
                     layer.BUNDLE + "CinemaCards/catalog.json"):
            self.assertTrue(layer.app_path(path), path)
        for path in ("NativeDownloads/README.md", "WireGuard/build-ios.sh", "AGENTS.md", "Makefile",
                     "scripts/pipeline.sh", ".github/workflows/build-ipa.yml", "icons/../private.png",
                     "tweak/Sources/Shared/Lyrics/PixieLyricsQueue.m", "tweak/Sources/Shared/Privacy/Privacy.x",
                     "tweak/Sources/Shared/WireGuard/SGWGCore.m", "icons/secret.p12", "out/build.ipa"):
            self.assertFalse(layer.app_path(path), path)

    def test_shared_table_preserves_upstream_entries(self):
        stock = b'/* stock */\n"settings.pixie.label" = "Stock";\n"settings.pixie.new" = "New";\n'
        app = (b'/* app */\n"settings.pixie.label" = "Old";\n"settings.pixie.stale" = "Stale";\n'
               b'"settings.echo.chat" = "Ask Echo";\n')
        merged = layer.localized(stock, app)
        self.assertIn(b'"settings.echo.chat" = "Ask Echo";', merged)
        self.assertIn(b'"settings.pixie.label" = "Stock";', merged)
        self.assertIn(b'"settings.pixie.new" = "New";', merged)
        self.assertNotIn(b'Stale', merged)
        self.assertNotIn(b'Old', merged)

    def test_requires_the_exact_release(self):
        with ZipFile(io.BytesIO(), "w") as archive:
            archive.writestr(layer.PREFIX + "version.txt", b"1.0.4-beta.2\n")
            with self.assertRaises(ValueError):
                layer.require_release(archive)

    def test_export_is_additive_and_reproducible(self):
        with tempfile.TemporaryDirectory() as directory, ZipFile(io.BytesIO(), "w") as archive:
            root = Path(directory)
            archive.comment = layer.COMMIT
            archive.writestr(layer.PREFIX + "version.txt", b"1.0.4-beta.2\n")
            archive.writestr(layer.PREFIX + "tweak/control", b"same\n")
            archive.writestr(layer.PREFIX + "icons/default.png", b"original")
            archive.writestr(layer.PREFIX + "icons/kept.png", b"upstream only")
            paths = {"tweak/control": b"same\r\n", "icons/default.png": b"custom",
                     "icons/new.png": b"new", "scripts/add-icons.sh": b"#!/bin/sh\r\n", "Makefile": b"local"}
            index = bytearray()
            for name, data in paths.items():
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
                mode = "100755" if name.endswith(".sh") else "100644"
                index.extend(f"{mode} hash 0\t{name}\0".encode())
            with patch.object(layer, "ROOT", root.resolve()), patch.object(layer.subprocess, "check_output", return_value=bytes(index)):
                one, two = root / "a.zip", root / "b.zip"
                for output in (one, two):
                    self.assertEqual(layer.export(archive, output), 3)
                self.assertEqual(one.read_bytes(), two.read_bytes())
                with ZipFile(one) as result:
                    self.assertEqual(result.namelist(), ["icons/default.png", "icons/new.png", "scripts/add-icons.sh"])
                    self.assertEqual(result.read("scripts/add-icons.sh"), b"#!/bin/sh\n")
                    self.assertEqual(result.getinfo("scripts/add-icons.sh").external_attr >> 16, 0o100755)
                with self.assertRaises(FileExistsError):
                    layer.export(archive, one)
