"""Generate the public YomiGoYomi site as static HTML using the standard library."""
import argparse
from calendar import month_name
from hashlib import sha256
from html import escape
import json
from pathlib import Path
import re
from shutil import copyfile, copytree
from string import Template
from xml.etree import ElementTree as ET

SOURCE = Path(__file__).resolve().parent
ROOT = SOURCE.parent
REPOSITORY = "https://github.com/ixiehao/Yomigoyomi"
BASE = "https://ixiehao.github.io/Yomigoyomi/"
AI_CRAWLERS = ("GPTBot", "OAI-SearchBot", "ChatGPT-User", "ClaudeBot", "Claude-SearchBot",
               "Claude-User", "PerplexityBot", "Google-Extended", "Applebot-Extended", "CCBot")
BRAND = {"en": "YomiGoYomi", "ja": "読みごよみ", "zh-Hans": "日语每日一读"}
ROUTES = {"en": "", "zh-Hans": "zh-hans/", "zh-Hant": "zh-hant/", "ja": "ja/"}
# Companion app suggested in the songs card. zh-Hant links to the simplified Chinese site;
# the link text says so.
RELATED = {
    "en": "https://ixiehao.github.io/SingYourWayUp/",
    "zh-Hans": "https://ixiehao.github.io/SingYourWayUp/zh/",
    "zh-Hant": "https://ixiehao.github.io/SingYourWayUp/zh/",
    "ja": "https://ixiehao.github.io/SingYourWayUp/ja/",
}
RELATED_LANG = {"en": "en", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hans", "ja": "ja"}
DIMENSIONS = {"hero": (1190, 904), "reading": (1060, 60), "song": (1060, 104), "voice": (808, 87)}
SCREENSHOT_VERSION = "v0.1.23"


def build(output):
    localizations = json.loads((SOURCE / "copy.json").read_text(encoding="utf-8"))
    release = json.loads((SOURCE / "release.json").read_text(encoding="utf-8"))
    template = Template((SOURCE / "page.html").read_text(encoding="utf-8"))
    version = release["version"]
    os_version = release["minimumMacOS"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not os_version.isdecimal():
        raise ValueError("Invalid release or macOS version")
    installers = release["installers"]
    if set(installers) != {"AppleSilicon", "Intel"} or any(type(size) is not int or size <= 0 for size in installers.values()):
        raise ValueError("Both published installers need a file size in bytes")
    if set(localizations) != set(ROUTES):
        raise ValueError("Page copy and published languages must match")
    text_keys = set(localizations["en"])
    for lang, copy in localizations.items():
        if set(copy) != text_keys:
            raise ValueError(f"Missing or extra translation keys in {lang}")
        for key in text_keys - {"routineSteps", "faq"}:
            if not isinstance(copy[key], str) or not copy[key].strip():
                raise ValueError(f"Blank {lang} translation for {key}")
        if len(copy["routineSteps"]) != 3 or len(copy["faq"]) != 3:
            raise ValueError(f"Missing learning steps or help entries in {lang}")

    assets = output / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    copyfile(SOURCE / "site.css", output / "site.css")
    # Keep previously published URLs available for external links and previews.
    copyfile(ROOT / "Assets/Logo.png", assets / "logo.png")
    for source in sorted((SOURCE / "assets").glob("*.jpg")) + sorted((SOURCE / "assets").glob("share-overview-*.png")):
        copyfile(source, assets / source.name)
    for name in ("reading", "song", "voice"):
        for source in (ROOT / "Assets/screenshots").glob(f"{name}-*.jpg"):
            copyfile(source, assets / source.name)
    copytree(SOURCE / "assets/optimized", assets / "optimized", dirs_exist_ok=True)
    copyfile(SOURCE / "assets/icon.png", assets / "icon.png")
    library = output / "library"
    library.mkdir(exist_ok=True)
    monthly = []
    issues = []
    for volume in sorted((ROOT / "library").glob("Yomigoyomi-Library-????-??.json"), reverse=True):
        data = volume.read_bytes()
        issue = json.loads(data)
        stamp = issue["issue"]
        if not re.fullmatch(r"20[0-9]{2}-(0[1-9]|1[0-2])", stamp) or volume.name != f"Yomigoyomi-Library-{stamp}.json":
            raise ValueError(f"Invalid monthly issue: {volume.name}")
        (library / volume.name).write_bytes(data)
        monthly.append((stamp, volume.name, len(issue["articles"])))
        issues.append({
            "month": stamp, "revision": issue["revision"], "articleCount": len(issue["articles"]),
            "size": len(data), "sha256": sha256(data).hexdigest(),
        })
    (library / "index.json").write_text(json.dumps({"version": 1, "issues": issues}), encoding="utf-8")

    urls = {lang: BASE + route for lang, route in ROUTES.items()}
    alternates = "\n".join(
        f'  <link rel="alternate" hreflang="{lang}" href="{url}">'
        for lang, url in {**urls, "x-default": urls["en"]}.items()
    )
    release_url = f"{REPOSITORY}/releases/tag/v{version}"
    downloads = {
        arch: f"{REPOSITORY}/releases/download/v{version}/Yomigoyomi-{version}-Mac-{arch}.dmg"
        for arch in installers
    }

    for lang, copy in localizations.items():
        brand = {**BRAND}
        if lang == "zh-Hant":
            brand.pop("zh-Hans")
            brand["zh-Hant"] = "日語每日一讀"
        brand_title = " · ".join(brand.values())
        route = ROUTES[lang]
        prefix = "../" if route else "./"
        path = output / route
        path.mkdir(parents=True, exist_ok=True)
        page = {key: escape(value.format(os=os_version)) for key, value in copy.items() if isinstance(value, str)}
        page["title"] = f'{escape(brand_title)}｜{page["title"]}'
        if max(installers.values()) >= 10_000_000:
            page["size"] = ""
        page["size_note"] = f'<p class="platform">{page["size"]}</p>' if page["size"] else ""

        page_files = {"hero": f"reader-{lang}.webp"}
        page_files.update({name: f"{name}-{lang}.webp" for name in ("reading", "song", "voice")})
        for name, filename in page_files.items():
            width, height = DIMENSIONS[name]
            page.update({f"{name}_image": f"{prefix}assets/optimized/{SCREENSHOT_VERSION}/{filename}", f"{name}_width": width, f"{name}_height": height})
        page["hero_mobile_image"] = f"{prefix}assets/optimized/{SCREENSHOT_VERSION}/reader-{lang}-720.webp"
        share = f"share-overview-{lang}.png"
        page["share_image"] = f"{BASE}assets/{share}"

        languages = []
        for other in ROUTES:
            current = ' aria-current="page"' if other == lang else ""
            languages.append(
                f'        <a href="{prefix}{ROUTES[other]}" hreflang="{other}" lang="{other}"{current}>'
                f'{escape(localizations[other]["label"])}</a>'
            )
        schema = {
            "@context": "https://schema.org",
            "@graph": [
                {
                    "@type": "SoftwareApplication",
                    "@id": urls[lang] + "#software",
                    "name": brand_title,
                    "alternateName": list(brand.values()),
                    "applicationCategory": "EducationalApplication",
                    "operatingSystem": f"macOS {os_version}+",
                    "softwareVersion": version,
                    "inLanguage": lang,
                    "url": urls[lang],
                    "description": copy["description"],
                    "screenshot": f'{BASE}assets/optimized/{SCREENSHOT_VERSION}/{page_files["hero"]}',
                    "downloadUrl": list(downloads.values()),
                    "offers": {"@type": "Offer", "price": 0, "priceCurrency": "USD", "url": urls[lang] + "#download"},
                },
                {
                    "@type": "FAQPage",
                    "@id": urls[lang] + "#faq",
                    "url": urls[lang],
                    "inLanguage": lang,
                    "mainEntity": [
                        {
                            "@type": "Question",
                            "name": question,
                            "acceptedAnswer": {"@type": "Answer", "text": answer},
                        }
                        for question, answer in copy["faq"]
                    ],
                },
            ],
        }
        monthly_links = []
        for stamp, filename, count in monthly:
            year, month = (int(part) for part in stamp.split("-"))
            label = f"{month_name[month]} {year}" if lang == "en" else f"{year} 年 {month} 月"
            monthly_links.append(
                f'<li><a href="{prefix}library/{filename}" download>'
                f'<span class="issue-cover">'
                f'<span class="issue-brand">読みごよみ <span aria-hidden="true">·</span> YomiGoYomi</span>'
                f'<span class="issue-number" aria-hidden="true">{month:02}</span>'
                f'<span class="issue-title">日本語の<br>時間</span>'
                f'<span class="issue-year">{year} <span aria-hidden="true">/</span> {month:02}</span>'
                f'</span>'
                f'<span class="issue-info"><strong>{escape(label)}</strong>'
                f'<small>{count} {escape(copy["monthlyCount"])}</small></span>'
                f'<span class="monthly-action">{escape(copy["monthlyDownload"])} <span aria-hidden="true">↗</span></span>'
                f'</a></li>'
            )
        page.update(
            lang=lang,
            monthly_links="\n".join(monthly_links),
            brand_title=escape(brand_title),
            brand_label=" · ".join(f'<span lang="{language}">{escape(name)}</span>' for language, name in brand.items()),
            prefix=prefix,
            home="./",
            canonical=urls[lang],
            markdown_url=urls[lang] + "index.md",
            llms_url=BASE + "llms.txt",
            alternates=alternates,
            other_og_locales="\n".join(
                f'  <meta property="og:locale:alternate" content="{escape(item["ogLocale"])}">'
                for key, item in localizations.items() if key != lang
            ),
            languages="\n".join(languages),
            schema=json.dumps(schema, ensure_ascii=False).replace("<", "\\u003c"),
            routine_steps="\n".join(f"            <li>{escape(step)}</li>" for step in copy["routineSteps"]),
            chip_help_url={"en": "https://support.apple.com/en-us/116943",
                           "zh-Hans": "https://support.apple.com/zh-cn/116943",
                           "zh-Hant": "https://support.apple.com/zh-tw/116943",
                           "ja": "https://support.apple.com/ja-jp/116943"}[lang],
            apple_url=downloads["AppleSilicon"],
            intel_url=downloads["Intel"],
            apple_size=f'{installers["AppleSilicon"] / 1_000_000:.1f}',
            intel_size=f'{installers["Intel"] / 1_000_000:.1f}',
            release_url=release_url,
            faq_items="\n".join(
                f"        <details><summary>{escape(question)}</summary><p>{escape(answer)}</p></details>"
                for question, answer in copy["faq"]
            ),
            repository=REPOSITORY,
            related_url=RELATED[lang],
            related_hreflang=RELATED_LANG[lang],
        )
        (path / "index.html").write_text(template.substitute(page), encoding="utf-8")
        markdown = [
            f"# {brand_title}", "", f"> {copy['description']}", "", f"<{urls[lang]}>", "",
            "## Practice", "", copy["heroDescription"], "",
            f"### {copy['readingTitle']}", "", copy["readingBody"], "",
            f"### {copy['songsTitle']}", "", copy["songsBody"], "",
            f"### {copy['voicesTitle']}", "", copy["voicesBody"], "",
            f"### {copy['routineTitle']}", "", copy["routineDescription"], "",
            *[f"- {step}" for step in copy["routineSteps"]], "",
            f"## {copy['downloadTitle']}", "", copy["downloadDescription"], "",
            f"- {copy['apple']}: [{downloads['AppleSilicon'].rsplit('/', 1)[-1]}]({downloads['AppleSilicon']})",
            f"- {copy['intel']}: [{downloads['Intel'].rsplit('/', 1)[-1]}]({downloads['Intel']})",
            f"- {copy['compatibility'].format(os=os_version)}",
            f"- [{copy['release']}]({release_url})", "",
            f"## {copy['monthlyTitle']}", "", copy["monthlyDescription"], "",
            f"## {copy['faqTitle']}", "",
            *[f"**{question}**  \n{answer}\n" for question, answer in copy["faq"]],
            f"## {copy['source']}", "", f"- [{copy['source']}]({REPOSITORY})",
            f"- [{copy['issues']}]({REPOSITORY}/issues)",
            f"- [{copy['credits']}]({REPOSITORY}/blob/main/LICENSE)", "",
        ]
        (path / "index.md").write_text("\n".join(markdown), encoding="utf-8")

    XHTML = "http://www.w3.org/1999/xhtml"
    ET.register_namespace("xhtml", XHTML)
    sitemap = ET.Element("urlset", xmlns="http://www.sitemaps.org/schemas/sitemap/0.9")
    sitemap_alternates = [(lang, urls[lang]) for lang in urls] + [("x-default", urls["en"])]
    for address in urls.values():
        entry = ET.SubElement(sitemap, "url")
        ET.SubElement(entry, "loc").text = address
        for hreflang, href in sitemap_alternates:
            ET.SubElement(entry, f"{{{XHTML}}}link", rel="alternate", hreflang=hreflang, href=href)
    ET.indent(sitemap)
    ET.ElementTree(sitemap).write(output / "sitemap.xml", encoding="utf-8", xml_declaration=True)
    (output / "robots.txt").write_text(
        "# Public product pages: AI search and answer crawlers are explicitly welcome.\n"
        "# The same agents are listed in the domain-root robots.txt: https://ixiehao.github.io/robots.txt\n"
        "User-agent: *\nAllow: /\n\n"
        + "".join(f"User-agent: {bot}\nAllow: /\n\n" for bot in AI_CRAWLERS)
        + f"Sitemap: {BASE}sitemap.xml\n",
        encoding="utf-8",
    )
    (output / "llms.txt").write_text(
        "# YomiGoYomi\n\n"
        f'> {localizations["en"]["description"]}\n\n'
        "## Pages\n\n"
        + "\n".join(f'- [{copy["label"]}]({urls[lang]}index.md)' for lang, copy in localizations.items())
        + f"\n\n## Requirement\n\n- macOS {os_version} or later, Apple silicon and Intel.\n"
        + f"\n## Optional\n\n- [Source and documentation]({REPOSITORY})\n"
        + f"- [Latest release]({REPOSITORY}/releases/latest)\n",
        encoding="utf-8",
    )
    (output / ".nojekyll").touch()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    build(parser.parse_args().output)
