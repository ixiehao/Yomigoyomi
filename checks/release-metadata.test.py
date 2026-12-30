"""Offline regression tests for the website release metadata generator."""
from copy import deepcopy
from pathlib import Path
import runpy
import unittest

metadata = runpy.run_path(
    str(Path(__file__).resolve().parent.parent / "scripts/release-metadata.py")
)["metadata"]

TAG = "v0.1.25"
PLIST = {"CFBundleShortVersionString": "0.1.25", "LSMinimumSystemVersion": "14.0"}
RELEASE = {
    "tagName": TAG,
    "url": f"https://github.com/ixiehao/Yomigoyomi/releases/tag/{TAG}",
    "isDraft": False,
    "isPrerelease": False,
    "assets": [
        {"name": "Yomigoyomi-0.1.25-Mac-AppleSilicon.dmg", "size": 9868900},
        {"name": "Yomigoyomi-0.1.25-Mac-AppleSilicon.dmg.sha256", "size": 105},
        {"name": "Yomigoyomi-0.1.25-Mac-Intel.dmg", "size": 9914497},
        {"name": "Yomigoyomi-0.1.25-Mac-Intel.dmg.sha256", "size": 98},
    ],
}


class ReleaseMetadataTests(unittest.TestCase):
    def test_published_release(self):
        self.assertEqual(metadata(TAG, RELEASE, PLIST), {
            "version": "0.1.25", "minimumMacOS": "14",
            "installers": {"AppleSilicon": 9868900, "Intel": 9914497},
        })

    def test_unpublished_or_wrong_release(self):
        for change in (
            {"isDraft": True},
            {"isPrerelease": True},
            {"tagName": "v0.1.24"},
            {"url": "https://github.com/other/Yomigoyomi/releases/tag/v0.1.25"},
        ):
            with self.subTest(change=change), self.assertRaises(ValueError):
                metadata(TAG, {**RELEASE, **change}, PLIST)

    def test_invalid_assets(self):
        for index in range(len(RELEASE["assets"])):
            changed = deepcopy(RELEASE)
            del changed["assets"][index]
            with self.subTest(missing=index), self.assertRaises(ValueError):
                metadata(TAG, changed, PLIST)
        for size in (0, -1, True, "9868900"):
            changed = deepcopy(RELEASE)
            changed["assets"][0]["size"] = size
            with self.subTest(size=size), self.assertRaises(ValueError):
                metadata(TAG, changed, PLIST)
        duplicate = {**RELEASE, "assets": RELEASE["assets"] + RELEASE["assets"][:1]}
        with self.assertRaises(ValueError):
            metadata(TAG, duplicate, PLIST)

    def test_tagged_app_metadata(self):
        for change in ({"CFBundleShortVersionString": "0.1.24"},
                       {"LSMinimumSystemVersion": "14.2"}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                metadata(TAG, RELEASE, {**PLIST, **change})


if __name__ == "__main__":
    unittest.main()
