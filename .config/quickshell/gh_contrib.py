#!/usr/bin/env python3
import os
import re
import sys
import urllib.request

DEFAULT_USER = "CaesarAkbarr"
DAYS = 140  # 20 weeks x 7 days
CACHE_PATH = os.path.expanduser("~/.cache/gh_contrib_cache.txt")


def fetch_levels(user: str) -> list[str]:
    url = f"https://github.com/users/{user}/contributions"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=10) as resp:
        html = resp.read().decode("utf-8", errors="ignore")

    cells = []
    for tag in re.findall(r"<td[^>]*data-date=[^>]*>", html):
        d = re.search(r'data-date="([^"]+)"', tag)
        lvl = re.search(r'data-level="([0-4])"', tag)
        if d and lvl:
            cells.append((d.group(1), lvl.group(1)))

    if not cells:
        raise RuntimeError("no contribution cells parsed")

    cells.sort(key=lambda x: x[0])
    recent = [lvl for _, lvl in cells[-DAYS:]]
    if len(recent) < DAYS:
        recent = ["0"] * (DAYS - len(recent)) + recent
    return recent


def main() -> None:
    user = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else DEFAULT_USER
    try:
        levels = fetch_levels(user)
        out = ",".join(levels)
        os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
        with open(CACHE_PATH, "w", encoding="utf-8") as f:
            f.write(out)
        print(out)
    except Exception:
        if os.path.exists(CACHE_PATH):
            cached = open(CACHE_PATH, encoding="utf-8").read().strip()
            if cached:
                print("CACHED:" + cached)
                return
        print("RETRY")


if __name__ == "__main__":
    main()
