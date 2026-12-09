#!/usr/bin/env python3
"""Build the offline kana lookup from an official EDRDG JMdict_e.gz snapshot."""

import argparse
import gzip
import hashlib
import re
import sqlite3
import tempfile
import unicodedata
from pathlib import Path
from xml.etree import ElementTree

SOURCE_URL = "https://www.edrdg.org/pub/Nihongo/JMdict_e.gz"
LICENSE_URL = "https://creativecommons.org/licenses/by-sa/4.0/"
KANJI = re.compile(r"[々\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U000323af]")
KANA = re.compile(r"[ぁ-ゖー・]+\Z")
KATAKANA_TO_HIRAGANA = str.maketrans({chr(c): chr(c - 0x60) for c in range(0x30A1, 0x30F7)})
FORM_POS = (
    ("v1", "v1-s"), ("v5u", "v5u-s", "v5aru"), ("v5k",), ("v5k-s",),
    ("v5g",), ("v5s",), ("v5t",), ("v5n",), ("v5b",), ("v5m",),
    ("v5r", "v5r-i"), ("adj-i", "adj-ix"), ("vk",),
)


def priority_codes(tags):
    priority = 0
    for tag in tags:
        if tag in {"news1", "ichi1", "spec1", "gai1"}:
            priority = max(priority, 3)
        elif tag in {"news2", "ichi2", "spec2", "gai2"}:
            priority = max(priority, 2)
        elif tag.startswith("nf"):
            priority = max(priority, 1)
    return priority


def entry_rows(entry, entities):
    extinct = {entities[tag] for tag in ("arch", "obs") if tag in entities}
    old_kanji = entities.get("oK")
    old_kana = entities.get("ok")
    senses = []
    part_of_speech = set()
    for sense in entry.findall("sense"):
        pos = {node.text for node in sense.findall("pos")}
        if pos:
            part_of_speech = pos
        if extinct.intersection(node.text for node in sense.findall("misc")):
            continue
        forms = sum(1 << index for index, tags in enumerate(FORM_POS)
                    if any(entities.get(tag) in part_of_speech for tag in tags))
        senses.append(({n.text for n in sense.findall("stagk")},
                       {n.text for n in sense.findall("stagr")}, forms))

    for form in entry.findall("k_ele"):
        kanji = form.findtext("keb", "")
        if not KANJI.search(kanji) or old_kanji in {n.text for n in form.findall("ke_inf")}:
            continue
        for reading in entry.findall("r_ele"):
            if reading.find("re_nokanji") is not None:
                continue
            if old_kana in {n.text for n in reading.findall("re_inf")}:
                continue
            restrictions = {n.text for n in reading.findall("re_restr")}
            if restrictions and kanji not in restrictions:
                continue
            original_kana = reading.findtext("reb", "")
            kana = unicodedata.normalize("NFKC", original_kana).translate(KATAKANA_TO_HIRAGANA)
            if not KANA.fullmatch(kana):
                continue
            relevant = [mask for ks, rs, mask in senses if
                        (not ks or kanji in ks) and (not rs or original_kana in rs)]
            if not relevant:
                continue
            forms = 0
            for mask in relevant:
                forms |= mask
            rank = priority_codes(node.text for node in [*form.findall("ke_pri"), *reading.findall("re_pri")] if node.text)
            yield unicodedata.normalize("NFC", kanji), kana, rank, forms


def metadata(source):
    with gzip.open(source, "rb") as stream:
        header = stream.read(65_536).decode("utf-8", errors="ignore")
    match = re.search(r"JMdict created: (\d{4}-\d{2}-\d{2})", header)
    if not match:
        raise ValueError("No JMdict snapshot timestamp found")
    with source.open("rb") as stream:
        checksum = hashlib.file_digest(stream, "sha256").hexdigest()
    return match.group(1), checksum, dict(re.findall(r'<!ENTITY\s+(\S+)\s+"([^"]+)"', header))


def build(source, target):
    date, checksum, entities = metadata(source)
    with tempfile.TemporaryDirectory(dir=target.parent) as temp_dir:
        candidate = Path(temp_dir) / "readings.sqlite"
        with sqlite3.connect(candidate) as database:
            database.executescript("""
                PRAGMA user_version = 1;
                CREATE TABLE readings (surface TEXT, kana TEXT, priority INTEGER NOT NULL,
                  forms INTEGER NOT NULL, PRIMARY KEY(surface, kana)) WITHOUT ROWID;
                CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
            """)
            database.executemany("INSERT INTO metadata VALUES (?, ?)", (
                ("source", SOURCE_URL), ("snapshot", date), ("source-sha256", checksum),
                ("license", LICENSE_URL), ("attribution", "Electronic Dictionary Research and Development Group, JMdict"),
            ))
            with gzip.open(source, "rb") as stream:
                events = ElementTree.iterparse(stream, events=("start", "end"))
                _, root = next(events)
                if root.tag != "JMdict":
                    raise ValueError("Expected an official JMdict XML document")
                rows = []
                for event, node in events:
                    if event != "end" or node.tag != "entry":
                        continue
                    rows.extend(entry_rows(node, entities))
                    if len(rows) >= 10_000:
                        insert(database, rows)
                        rows.clear()
                    root.clear()
                insert(database, rows)
            count, headwords = database.execute("SELECT COUNT(*), COUNT(DISTINCT surface) FROM readings").fetchone()
            if count < 100_000 or database.execute(
                "SELECT 1 FROM readings WHERE surface='百舌鳥' AND kana='もず'"
            ).fetchone() != (1,):
                raise ValueError("Missing expected JMdict content")
            database.commit()
            database.execute("VACUUM")
        candidate.replace(target)
    print(f"JMdict {date}: {count:,} spelling-reading pairs for {headwords:,} written forms")


def insert(database, rows):
    database.executemany("""
        INSERT INTO readings(surface, kana, priority, forms) VALUES (?, ?, ?, ?)
        ON CONFLICT(surface, kana) DO UPDATE SET
          priority=max(readings.priority, excluded.priority), forms=readings.forms | excluded.forms
    """, rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="official JMdict_e.gz XML snapshot")
    parser.add_argument("output", type=Path, help="path for the generated SQLite database")
    options = parser.parse_args()
    build(options.source, options.output)
