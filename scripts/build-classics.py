#!/usr/bin/env python3
"""Build a fixed edition of Yomigoyomi's Aozora reading excerpts."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
from html.parser import HTMLParser
import io
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlsplit
from zipfile import ZipFile


INDEX = "https://www.aozora.gr.jp/index_pages/list_person_all_extended_utf8.zip"
AUTHORS = """
夏目漱石 森鴎外 芥川竜之介 岡本綺堂 泉鏡花 宮沢賢治 有島武郎 国木田独歩 正岡子規
与謝野晶子 梶井基次郎 寺田寅彦 夢野久作 小酒井不木 菊池寛 島崎藤村 伊藤左千夫
北原白秋 徳田秋声 幸田露伴 田山花袋 鈴木三重吉 岡本かの子 樋口一葉 石川啄木
長谷川時雨 渡辺温 横光利一 若山牧水 新渡戸稲造 中里介山 江見水蔭 二葉亭四迷
内田魯庵 徳冨蘆花 木暮理太郎 淡島寒月 平林初之輔 佐左木俊郎 黒島伝治 葉山嘉樹
""".split()
FEATURED = """
坊っちゃん 吾輩は猫である こころ 草枕 三四郎 鼻 羅生門 トロッコ 杜子春 蜜柑 河童 舞姫 高瀬舟 山椒大夫
雁 外科室 高野聖 銀河鉄道の夜 やまなし セロ弾きのゴーシュ カイロ団長 よだかの星
檸檬 桜の樹の下には 冬の日 野菊の墓 武蔵野 たけくらべ にごりえ 恩讐の彼方に 風立ちぬ 一房の葡萄
""".split()
PHRASE = re.compile(r"〔([^｜〕]+)｜[^〕]+〕")
SENTENCE = re.compile(r"〔[^〕]+〕|[。！？!?]+[」』）】]*|.", re.S)
KANA = re.compile(r"[ぁ-ゖァ-ヺー・]+")
YEAR = re.compile(r"(?<![0-9])(?:1[6-9]|20)[0-9]{2}(?![0-9])")


def download(url, cache):
    if cache.is_file():
        return cache.read_bytes()
    if urlsplit(url).hostname != "www.aozora.gr.jp":
        raise ValueError(f"Unexpected source {url}")
    result = subprocess.run(
        ["curl", "--fail", "--silent", "--show-error", "--max-time", "18",
         "--max-filesize", str(12 * 1024 * 1024), "--proto", "=https",
         "--user-agent", "Yomigoyomi catalog builder", url],
        capture_output=True, check=False,
    )
    if result.returncode != 0:
        raise ValueError(result.stderr.decode(errors="replace").strip())
    content = result.stdout
    cache.write_bytes(content)
    return content


class AozoraBody(HTMLParser):
    def __init__(self):
        super().__init__()
        self.depth = 0
        self.skip = ""
        self.base = None
        self.reading = ""
        self.ruby_mode = ""
        self.line = ""
        self.lines = []

    def paragraph(self):
        line, self.line = self.line.strip(), ""
        if line:
            self.lines.append(line)

    def handle_starttag(self, tag, attrs):
        classes = dict(attrs).get("class", "").split()
        if tag == "div" and "main_text" in classes:
            self.depth = 1
            return
        if not self.depth or self.skip:
            return
        if tag in ("script", "style", "h1", "h2", "h3", "h4", "h5", "h6") or (
            tag == "span" and any(key in classes for key in ("notes", "chuki"))
        ):
            self.skip = tag
            return
        if tag == "div":
            self.depth += 1
            self.paragraph()
        elif tag in ("br", "p"):
            self.paragraph()
        elif tag in ("img", "table"):
            self.line += "\ufffd"
        elif tag == "ruby":
            self.base, self.reading, self.ruby_mode = "", "", "base"
        elif self.base is not None and tag in ("rb", "rt", "rp"):
            self.ruby_mode = {"rb": "base", "rt": "reading", "rp": "ignore"}[tag]

    def handle_endtag(self, tag):
        if not self.depth:
            return
        if self.skip:
            if self.skip == tag:
                self.skip = ""
            return
        if tag == "div":
            self.paragraph()
            self.depth -= 1
        elif tag == "p":
            self.paragraph()
        elif tag == "ruby" and self.base is not None:
            base, reading = self.base.strip(), self.reading.strip()
            self.line += f"〔{base}｜{reading}〕" if base and KANA.fullmatch(reading) else base
            self.base = None

    def handle_data(self, data):
        if not self.depth or self.skip:
            return
        value = data.replace("\r", "").replace("\n", "").replace("\t", "")
        if self.base is None:
            self.line += value
        elif self.ruby_mode == "base":
            self.base += value
        elif self.ruby_mode == "reading":
            self.reading += value


def plain(marked):
    return PHRASE.sub(r"\1", marked)


def sentences(line):
    current = ""
    for match in SENTENCE.finditer(line):
        token = match[0]
        current += token
        if token[0] in "。！？!?":
            yield current
            current = ""
    if current.strip():
        yield current


def excerpt(lines):
    groups = []
    length = 0
    for line in lines:
        source = plain(line)
        if "\ufffd" in source or "※" in source or "［＃" in source or any(mark in source for mark in "〔〕《》") or not re.search(r"[ぁ-ゖァ-ヺ一-龯]", source):
            if groups:
                break
            continue
        if len(source) < 16 and not groups and not re.search(r"[。！？]", source):
            continue
        group = []
        for sentence in sentences(line):
            size = len(plain(sentence).strip())
            if size + length > 520:
                if size > 520 and not groups and not group:
                    return []
                if group:
                    groups.append(group)
                return groups if length >= 115 else []
            group.append(sentence)
            length += size
            if length >= 300:
                break
        if group:
            groups.append(group)
        if length >= 300:
            break
    return groups if length >= 115 else []


def eligible(index_bytes):
    rows_by_work = defaultdict(list)
    with ZipFile(io.BytesIO(index_bytes)) as archive:
        with archive.open("list_person_all_extended_utf8.csv") as source:
            for row in csv.DictReader(io.TextIOWrapper(source, encoding="utf-8-sig")):
                rows_by_work[row["作品ID"]].append(row)
    by_author = defaultdict(list)
    for rows in rows_by_work.values():
        if len(rows) != 1:
            continue
        row = rows[0]
        author = row["姓"] + row["名"]
        years = YEAR.findall(row["初出"])
        death = row["没年月日"][:4]
        if (
            author not in AUTHORS or row["役割フラグ"] != "著者" or row["原題"]
            or row["作品著作権フラグ"] != "なし" or row["人物著作権フラグ"] != "なし"
            or row["文字遣い種別"] != "新字新仮名" or not row["XHTML/HTMLファイルURL"]
            or not death.isdecimal() or int(death) > 1948
            or not years or max(map(int, years)) > 1930
            or re.search(r"翻訳|序文|跋文|編集後記|書簡|の序$|序に代えて", row["作品名"])
            or row["作品名"] in {"蜘蛛の糸", "注文の多い料理店"}
        ):
            continue
        by_author[author].append(row)
    for works in by_author.values():
        works.sort(key=lambda row: (
            0 if row["作品名"] in FEATURED else 1,
            0 if re.search(r"91[0348]", row["分類番号"]) else 1,
            int(row["作品ID"]),
        ))
    for position in range(max(map(len, by_author.values()))):
        for author in AUTHORS:
            if position < len(by_author[author]):
                yield by_author[author][position]


def record(row, cache, offline):
    work = row["作品ID"]
    url = row["XHTML/HTMLファイルURL"]
    cached = cache / f"{work}.html"
    if offline and not cached.is_file():
        return None
    try:
        content = download(url, cached)
        encoding = "utf-8-sig" if b"utf-8" in content[:500].lower() else "cp932"
        parser = AozoraBody()
        parser.feed(content.decode(encoding))
        paragraphs = excerpt(parser.lines)
    except (OSError, UnicodeError, ValueError) as error:
        print(f"{work} {error}", file=sys.stderr)
        return None
    if not paragraphs:
        return None
    author = row["姓"] + row["名"]
    title = row["作品名"]
    reading = row["作品名読み"]
    if KANA.fullmatch(reading) and re.search(r"[一-龯]", title) and not any(c in title for c in "〔〕｜"):
        title = f"〔{title}｜{reading}〕"
    return {
        "id": f"aozora-{work}", "title": title, "category": "classic", "author": author,
        "sourceTitle": "青空文庫", "sourceURL": row["図書カードURL"],
        "paragraphs": paragraphs, "vocabulary": {},
        "provenance": {
            "textURL": url, "publication": row["初出"], "authorDeath": row["没年月日"],
            "edition": row["底本名1"], "editionPublisher": row["底本出版社名1"],
            "editionDate": row["底本初版発行年1"], "transcribedBy": row["入力者"],
            "proofreadBy": row["校正者"],
        },
    }


def main():
    command = argparse.ArgumentParser(description=__doc__)
    command.add_argument("cache", type=Path)
    command.add_argument("output", type=Path)
    command.add_argument("--manifest", type=Path, help="Use the exact catalog IDs in this JSON edition")
    command.add_argument("--offline", action="store_true", help="Use cached XHTML files only")
    args = command.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    index = download(INDEX, args.cache / "aozora.zip")
    candidates = list(eligible(index))
    if args.manifest:
        by_id = {row["作品ID"]: row for row in candidates}
        candidates = [by_id[item["id"].removeprefix("aozora-")] for item in json.loads(args.manifest.read_text())]
    output = []
    titles = set()
    authors = Counter()
    with ThreadPoolExecutor(max_workers=8) as pool:
        for offset in range(0, len(candidates), 32):
            for item in pool.map(lambda row: record(row, args.cache, args.offline), candidates[offset:offset + 32]):
                if item is None:
                    continue
                key = item["author"], plain(item["title"])
                if key in titles or authors[item["author"]] >= 24:
                    continue
                titles.add(key)
                authors[item["author"]] += 1
                output.append(item)
                if len(output) == 320:
                    break
            print(f"{len(output)} valid excerpts", flush=True)
            if len(output) == 320:
                break
    if len(output) != 320:
        raise SystemExit(f"Expected 320 distinct works, found {len(output)}")
    args.output.write_text(json.dumps(output, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
