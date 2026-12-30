"""Generate website download metadata from a published GitHub Release."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
REPOSITORY = "ixiehao/Yomigoyomi"
ARCHITECTURES = ("AppleSilicon", "Intel")


def metadata(tag, release, plist):
    if release["tagName"] != tag or release["url"] != f"https://github.com/{REPOSITORY}/releases/tag/{tag}":
        raise ValueError("Release tag or repository does not match")
    if release["isDraft"] is not False or release["isPrerelease"] is not False:
        raise ValueError("The website requires a published, stable release")
    version = tag[1:]
    if plist["CFBundleShortVersionString"] != version:
        raise ValueError("Release tag and tagged app version do not match")
    minimum = re.fullmatch(r"([0-9]+)(?:\.0)?", plist["LSMinimumSystemVersion"])
    if not minimum:
        raise ValueError("The website requires a whole-number minimum macOS version")

    sizes = {}
    for asset in release["assets"]:
        name = asset["name"]
        if name in sizes:
            raise ValueError(f"Duplicate release asset: {name}")
        size = asset["size"]
        if type(size) is not int or size <= 0:
            raise ValueError(f"Invalid release asset size: {name}")
        sizes[name] = size

    installers = {}
    for arch in ARCHITECTURES:
        name = f"Yomigoyomi-{version}-Mac-{arch}.dmg"
        if name not in sizes or f"{name}.sha256" not in sizes:
            raise ValueError(f"Release needs both {name} and its SHA-256 file")
        installers[arch] = sizes[name]
    return {"version": version, "minimumMacOS": minimum[1], "installers": installers}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag", help="Published release tag, for example v0.1.25")
    parser.add_argument("--release-json", type=Path,
                        help="Preview a saved gh release view JSON record offline")
    parser.add_argument("--write", action="store_true",
                        help="Update website/release.json; default prints the proposed JSON")
    args = parser.parse_args()
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", args.tag):
        parser.error("Expected a stable release tag vMAJOR.MINOR.PATCH")
    if args.write and args.release_json:
        parser.error("--write requires a live published release lookup")
    try:
        plist = plistlib.loads(subprocess.check_output(
            ["git", "show", f"refs/tags/{args.tag}:Resources/Info.plist"], cwd=ROOT))
        if args.release_json:
            release = json.loads(args.release_json.read_text(encoding="utf-8"))
        else:
            release = json.loads(subprocess.check_output(
                ["gh", "release", "view", args.tag, "--repo", REPOSITORY,
                 "--json", "tagName,isDraft,isPrerelease,assets,url"], cwd=ROOT))
        data = json.dumps(metadata(args.tag, release, plist), indent=2) + "\n"
        if args.write:
            destination = ROOT / "website/release.json"
            if destination.read_text(encoding="utf-8") == data:
                print(f"Already up to date: {destination}")
                return
            # Write the complete metadata before replacing the current version.
            with tempfile.NamedTemporaryFile(
                mode="w", encoding="utf-8", dir=destination.parent, delete=False
            ) as stream:
                temporary = Path(stream.name)
            try:
                temporary.write_text(data, encoding="utf-8")
                temporary.chmod(destination.stat().st_mode & 0o777)
                os.replace(temporary, destination)
            finally:
                temporary.unlink(missing_ok=True)
            print(f"Updated {destination}")
        else:
            sys.stdout.write(data)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Release metadata: {error}\n")


if __name__ == "__main__":
    main()
