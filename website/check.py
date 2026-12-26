"""Check public pages, their links, and search metadata before deployment."""
import argparse
from hashlib import sha256
from html.parser import HTMLParser
import json
import struct
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from xml.etree import ElementTree as ET

from build import BASE, RELATED, RELATED_LANG, REPOSITORY, ROUTES


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.tags = {}
        self.ids = set()
        self.schema = ""
        self.in_schema = False
        self.feed(path.read_text(encoding="utf-8"))
        self.close()

    def handle_starttag(self, tag, attributes):
        attrs = dict(attributes)
        self.tags.setdefault(tag, []).append(attrs)
        if "id" in attrs:
            self.ids.add(attrs["id"])
        if tag == "script":
            self.in_schema = attrs.get("type") == "application/ld+json"

    def handle_endtag(self, tag):
        if tag == "script":
            self.in_schema = False

    def handle_data(self, data):
        if self.in_schema:
            self.schema += data


def dimensions(path):
    data = path.read_bytes()
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return struct.unpack(">II", data[16:24])
    if data[:2] == b"\xff\xd8":
        pos = 2
        while pos + 9 < len(data):
            assert data[pos] == 0xff, path
            marker = data[pos + 1]
            length = int.from_bytes(data[pos + 2:pos + 4], "big")
            if marker in {0xc0, 0xc1, 0xc2, 0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf}:
                return int.from_bytes(data[pos + 7:pos + 9], "big"), int.from_bytes(data[pos + 5:pos + 7], "big")
            pos += length + 2
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        offset = 12
        while offset + 8 <= len(data):
            kind = data[offset:offset + 4]
            length = int.from_bytes(data[offset + 4:offset + 8], "little")
            if kind == b"VP8L" and data[offset + 8] == 0x2f:
                bits = int.from_bytes(data[offset + 9:offset + 13], "little")
                return (bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1
            offset += 8 + length + (length & 1)
    raise AssertionError(f"Unsupported or non-lossless image: {path}")


def check(root):
    urls = {lang: BASE + route for lang, route in ROUTES.items()}
    alternates = {**urls, "x-default": BASE}
    pages = {lang: Page(root / route / "index.html") for lang, route in ROUTES.items()}
    sitemap = ET.parse(root / "sitemap.xml")
    assert {node.text for node in sitemap.findall(".//{*}loc")} == set(urls.values()), "Sitemap URLs"
    for entry in sitemap.findall(".//{*}url"):
        links = {link.get("hreflang"): link.get("href")
                 for link in entry.findall("{http://www.w3.org/1999/xhtml}link")}
        assert links == alternates, ("Sitemap alternates", entry.find("{*}loc").text)
    robots = (root / "robots.txt").read_text(encoding="utf-8")
    assert f"Sitemap: {BASE}sitemap.xml" in robots and "Allow: /" in robots, "robots.txt"
    llms = (root / "llms.txt").read_text(encoding="utf-8")
    assert all(url + "index.md" in llms for url in urls.values()), "llms.txt locale links"
    for lang, route in ROUTES.items():
        markdown = (root / route / "index.md").read_text(encoding="utf-8")
        assert markdown.startswith("# YomiGoYomi") and urls[lang] in markdown, (lang, "index.md")

    index = json.loads((root / "library/index.json").read_text(encoding="utf-8"))
    assert index["version"] == 1, "Monthly catalogue version"
    for issue in index["issues"]:
        name = f'Yomigoyomi-Library-{issue["month"]}.json'
        data = (root / "library" / name).read_bytes()
        volume = json.loads(data)
        assert len(data) == issue["size"] and sha256(data).hexdigest() == issue["sha256"], name
        assert volume["issue"] == issue["month"] and volume["revision"] == issue["revision"], name
        assert len(volume["articles"]) == issue["articleCount"], name

    for lang, page in pages.items():
        tags = page.tags
        address = urls[lang]
        meta = {tag.get("name", tag.get("property")): tag["content"] for tag in tags["meta"] if "content" in tag}
        assert tags["html"] == [{"lang": lang}] and len(tags["h1"]) == 1, lang
        assert len(tags["title"]) == 1 and meta["description"], lang
        assert [tag["href"] for tag in tags["link"] if tag["rel"] == "canonical"] == [address], lang
        assert {tag["hreflang"]: tag["href"] for tag in tags["link"]
                if tag["rel"] == "alternate" and "hreflang" in tag} == alternates, lang
        markdown_links = [tag["href"] for tag in tags["link"]
                          if tag["rel"] == "alternate" and tag.get("type") == "text/markdown"]
        assert markdown_links == [address + "index.md"], (lang, "Markdown alternate")
        described = [tag["href"] for tag in tags["link"] if tag["rel"] == "describedby"]
        assert described == [BASE + "llms.txt"], (lang, "AI reading index link")
        assert meta["og:url"] == address and meta["twitter:image"] == meta["og:image"], lang
        assert meta["og:image"].startswith(BASE) and (root / meta["og:image"][len(BASE):]).is_file(), lang
        share = root / meta["og:image"][len(BASE):]
        assert meta["og:image:type"] == "image/png" and meta["og:image:width"] == "1200" and meta["og:image:height"] == "630", lang
        assert meta["og:image:alt"] and meta["twitter:image:alt"] and share.suffix == ".png", lang
        assert dimensions(share) == (1200, 630), lang
        images = tags["img"]
        assert len(images) == 5 and all(int(img["width"]) > 0 and int(img["height"]) > 0 for img in images), lang
        hero = images[1]
        assert hero.get("fetchpriority") == "high" and "loading" not in hero, lang
        assert all(img.get("loading") == "lazy" and img.get("decoding") == "async" for img in images[2:]), lang
        assert len([img for img in images if img.get("fetchpriority") == "high"]) == 1, lang
        for img in images:
            image_url = urljoin(address, img["src"])
            assert image_url.startswith(BASE), (lang, image_url)
            size = dimensions(root / image_url[len(BASE):])
            if img is hero or img in images[2:]:
                assert size == (int(img["width"]), int(img["height"])), (lang, img["src"], size)
        srcset = hero["srcset"].split(", ")
        assert len(srcset) == 2 and hero.get("sizes"), lang
        for item in srcset:
            reference, width = item.rsplit(" ", 1)
            image_url = urljoin(address, reference)
            assert image_url.startswith(BASE) and dimensions(root / image_url[len(BASE):])[0] == int(width[:-1]), (lang, item)


        structured = json.loads(page.schema)
        graph = structured["@graph"] if "@graph" in structured else [structured]
        schema = next(node for node in graph if node["@type"] == "SoftwareApplication")
        faq = next((node for node in graph if node["@type"] == "FAQPage"), None)
        assert faq is not None and faq["inLanguage"] == lang, (lang, "FAQPage node")
        assert faq["mainEntity"] and all(
            item["@type"] == "Question" and item["name"].strip()
            and item["acceptedAnswer"]["@type"] == "Answer" and item["acceptedAnswer"]["text"].strip()
            for item in faq["mainEntity"]
        ), (lang, "FAQ entries")
        assert schema["offers"]["price"] == 0, lang
        assert schema["inLanguage"] == lang and schema["url"] == address, lang
        if lang == "zh-Hant":
            traditional = "YomiGoYomi · 読みごよみ · 日語每日一讀"
            markup = (root / ROUTES[lang] / "index.html").read_text(encoding="utf-8")
            assert meta["og:site_name"] == traditional and schema["name"] == traditional, lang
            assert markup.count('<span lang="zh-Hant">日語每日一讀</span>') == 2, lang
            assert f"<title>{traditional}｜" in markup, lang
        release = schema["softwareVersion"]
        release_files = {f"{REPOSITORY}/releases/download/v{release}/Yomigoyomi-{release}-Mac-{arch}.dmg"
                         for arch in ("AppleSilicon", "Intel")}
        assert set(schema["downloadUrl"]) == release_files, lang
        assert {tag["href"] for tag in tags["a"] if tag["href"].endswith(".dmg")} == release_files, lang

        related = [tag for tag in tags["a"] if tag.get("href") == RELATED[lang]]
        assert len(related) == 1 and related[0].get("hreflang") == RELATED_LANG[lang], (lang, "Related app link")

        for element, attr in (("a", "href"), ("link", "href"), ("img", "src")):
            for tag in tags[element]:
                reference = tag[attr]
                if not urlsplit(reference).netloc:
                    target = urljoin(address, reference)
                    resource, _, anchor = target.partition("#")
                    assert resource.startswith(BASE), (lang, reference)
                    path = root / resource[len(BASE):]
                    assert (path / "index.html" if path.is_dir() else path).is_file(), (lang, reference)
                    if anchor:
                        assert resource == address and anchor in page.ids, (lang, reference)

    print(f"Verified {len(pages)} locales, sitemap, metadata, assets, and download links")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    check(parser.parse_args().output)
