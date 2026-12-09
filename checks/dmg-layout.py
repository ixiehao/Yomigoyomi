"""Verify Finder settings and public resources on the read-only installer."""
import json
from pathlib import Path
import re
from sys import argv

from ds_store import DSStore
from mac_alias import Alias


def alias_text(value):
    return value.decode("utf-8") if isinstance(value, bytes) else value


mount = Path(argv[1]).resolve()
background = mount / ".background.png"
assert background.is_file(), "Missing Finder background"
assert (mount / ".VolumeIcon.icns").is_file(), "Missing volume icon"
assert (mount / "Applications").readlink() == Path("/Applications")
assert (mount / "Yomigoyomi.app" / "Contents" / "Info.plist").is_file()

with DSStore.open(str(mount / ".DS_Store"), "r") as store:
    assert store["."]["icvl"] == (b"type", b"icnv"), "Icon view was not saved"
    window = store["."]["bwsp"]
    assert window["WindowBounds"] == "{{180, 120}, {640, 390}}", window
    assert not window["ShowToolbar"] and not window["ShowSidebar"], window
    view = store["."]["icvp"]
    assert view["backgroundType"] == 2 and view["iconSize"] == 112, view
    assert view["arrangeBy"] == "none" and not list(store.find(".", b"pBBk"))
    assert store["Yomigoyomi.app"]["Iloc"] == (176, 187)
    assert store["Applications"]["Iloc"] == (464, 187)
    saved = Alias.from_bytes(view["backgroundImageAlias"])
    actual = Alias.for_file(str(background))
    assert saved.target.cnid == actual.target.cnid
    assert saved.target.creation_date == actual.target.creation_date
    assert saved.volume.creation_date == actual.volume.creation_date
    assert alias_text(saved.volume.name) == alias_text(actual.volume.name)
    assert alias_text(saved.target.posix_path) == alias_text(actual.target.posix_path)
print("Finder layout passed: background alias, volume icon, app and Applications positions.")

resources = mount / "Yomigoyomi.app" / "Contents" / "Resources"
private_content = re.compile(r"no[. _-]*7\b|tech-suzuki-osamu|suzuki-quote-|osamugoroku|鈴木修|铃木修", re.I)
for file in resources.rglob("*"):
    if file.is_file():
        assert file.suffix.lower() not in {".pdf", ".mxl", ".musicxml", ".midi", ".mid", ".mp3", ".wav", ".zip"}
        if file.suffix in {".json", ".md", ".js", ".txt"}:
            assert not private_content.search(file.read_text(encoding="utf-8")), file
assert sorted(file.name for file in resources.rglob("*.sqlite")) == ["JMdict-readings.sqlite", "word-glosses.sqlite"]
with (resources / "songs.json").open(encoding="utf-8") as stream:
    songs = json.load(stream)
assert len(songs) == 35
for item in songs:
    date = re.search(r"[12][0-9]{3}", item["sourceTitle"])
    assert date and int(date[0]) <= 1923, item["id"]
    assert item["song"]["phrases"] and item["song"]["vocals"], item["id"]
assert "learningUseOnly" in (resources / "Web" / "index.html").read_text(encoding="utf-8")
print("Public catalog passed: 35 singable songs and no private materials in the installer.")
