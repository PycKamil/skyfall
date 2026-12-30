#!/usr/bin/env python3
"""Download the screenshots of `skyfall bench pointing` into build/pointing/.

They come from their publishers at a pinned revision; each file is checked
against the SHA-256 in bench/pointing/cases.json. Of a dataset that is one big
zip only the bytes of the pictures needed are read. Run again to resume.
"""
import hashlib
import json
import sys
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDER = ROOT / "build/pointing"


def fetch(image):
    file = FOLDER / f"{image['sha256']}.png"
    if file.exists():
        return None
    try:
        request = urllib.request.Request(image["url"])
        part = image.get("zip")
        if part:
            last = part["offset"] + part["bytes"] - 1
            request.add_header("Range", f"bytes={part['offset']}-{last}")
        with urllib.request.urlopen(request, timeout=60) as response:
            if part and response.status != 206:
                return f"{image['url']}: the server sent the whole zip"
            data = response.read()
        if part:
            data = zlib.decompress(data, wbits=-15)
    except (OSError, zlib.error) as error:
        return f"{image['url']}: {error}"
    if hashlib.sha256(data).hexdigest() != image["sha256"]:
        return f"{image['url']}: not the expected file"
    unfinished = file.with_suffix(".part")
    unfinished.write_bytes(data)
    unfinished.rename(file)
    return None


def main():
    images = json.loads((ROOT / "bench/pointing/cases.json").read_text())["images"]
    FOLDER.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        failed = [problem for problem in pool.map(fetch, images) if problem]
    print(f"{len(images) - len(failed)} of {len(images)} screenshots in {FOLDER.relative_to(ROOT)}")
    if failed:
        sys.exit("\n".join(failed))


if __name__ == "__main__":
    main()
