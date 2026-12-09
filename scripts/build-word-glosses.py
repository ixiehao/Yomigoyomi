#!/usr/bin/env python3
"""Extract learner-facing glosses from a Tomoshi open dictionary snapshot."""

import hashlib
import json
import sqlite3
import sys
import unicodedata
from pathlib import Path


SNAPSHOT = "v2026-11-16"
PUBLISHED = f"https://github.com/tomoshi-app/tomoshi-dict-data/releases/tag/{SNAPSHOT}"
EXTRA_FORMS = ("百舌鳥", "走馬灯", "連れて", "掴む", "雨")


def kana(text):
    return "".join(chr(ord(ch) - 96) if "ァ" <= ch <= "ヶ" else ch
                   for ch in unicodedata.normalize("NFC", text))


def compact(groups, separator):
    senses = []
    for group in groups:
        glosses = dict.fromkeys(text.strip() for text in group if text.strip())
        sense = separator.join(glosses)
        if sense and sense not in senses:
            senses.append(sense)
        if len(senses) == 2:
            break
    return separator.join(senses)[:180].strip()


def chinese(raw):
    senses = json.loads(raw or "{}").get("senses", {}).values()
    return compact(([gloss["text"] for gloss in sense.get("glosses", [])]
                    for sense in senses), "；")


def build(source, output):
    if output.exists():
        raise SystemExit(f"Write a new candidate file before replacing {output}")

    with sqlite3.connect(f"{source.resolve().as_uri()}?mode=ro", uri=True) as upstream, sqlite3.connect(output) as result:
        result.executescript("""
            CREATE TABLE meanings (
                id INTEGER PRIMARY KEY, kana TEXT NOT NULL,
                hans TEXT NOT NULL, hant TEXT NOT NULL, english TEXT NOT NULL, japanese TEXT NOT NULL
            );
            CREATE TABLE forms (surface TEXT NOT NULL, priority INTEGER NOT NULL, id INTEGER NOT NULL,
                                PRIMARY KEY(surface, priority, id)) WITHOUT ROWID;
            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        """)
        upstream.execute("CREATE TEMP TABLE selected(id TEXT PRIMARY KEY, rank INTEGER NOT NULL)")
        upstream.execute("INSERT INTO selected SELECT entry_id, rank FROM freq_rank WHERE rank <= 20000")
        upstream.executemany("""
            INSERT OR IGNORE INTO selected SELECT entry_id, 20001 FROM forms WHERE text=?
        """, ((form,) for form in EXTRA_FORMS))
        entries = upstream.execute("""
            SELECT e.id, e.data, s.data, t.data, j.glosses FROM selected
            JOIN entries e ON e.id=selected.id
            LEFT JOIN zh_defs s ON s.entry_id=e.id AND s.locale='zh-CN'
            LEFT JOIN zh_defs_zhtw t ON t.entry_id=e.id AND t.locale='zh-TW'
            LEFT JOIN jpn_defs j ON j.entry_id=e.id
        """)
        for identifier, raw, hans, hant, japanese in entries:
            entry = json.loads(raw)
            readings = list(dict.fromkeys(kana(item["text"]) for item in entry["kana"]))
            english = compact(([gloss["text"] for gloss in sense["glosses"] if gloss["lang"] == "eng"]
                               for sense in entry["senses"]), "; ")
            ja = compact(([gloss] for gloss in json.loads(japanese or "[]")), "。")
            if identifier == "1171900":
                ja = "空から降ってくる水のしずく。"
            result.execute("INSERT OR IGNORE INTO meanings VALUES (?, ?, ?, ?, ?, ?)",
                           (int(identifier), json.dumps(readings, ensure_ascii=False), chinese(hans), chinese(hant), english, ja))
        forms = upstream.execute("""
            SELECT f.text, selected.rank + (1 - f.is_common) * 25000, f.entry_id
            FROM selected JOIN forms f ON f.entry_id=selected.id
        """)
        result.executemany("INSERT OR IGNORE INTO forms VALUES (?, ?, ?)",
                           ((unicodedata.normalize("NFC", surface), priority, int(identifier))
                            for surface, priority, identifier in forms))
        with source.open("rb") as source_file:
            checksum = hashlib.file_digest(source_file, "sha256").hexdigest()
        result.executemany("INSERT INTO metadata VALUES (?, ?)", (
            ("source", PUBLISHED), ("source-sha256", checksum), ("license", "CC BY-SA 4.0"),
            ("attribution", "Electronic Dictionary Research and Development Group; Tomoshi (Y1Z); Japanese Wiktionary contributors"),
        ))
        result.commit()
        result.execute("VACUUM")
        print(result.execute("SELECT COUNT(*) FROM meanings").fetchone()[0], "entries")


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
