#!/usr/bin/env python3
import re
import sys
import urllib.request

DEFAULT_USER = "CaesarAkbarr"
DAYS = 140  # 20 weeks x 7 days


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

    cells.sort(key=lambda x: x[0])
    recent = [lvl for _, lvl in cells[-DAYS:]]
    if len(recent) < DAYS:
        recent = ["0"] * (DAYS - len(recent)) + recent
    return recent


def main() -> None:
    user = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else DEFAULT_USER
    try:
        levels = fetch_levels(user)
    except Exception:
        levels = ["0"] * DAYS
    print(",".join(levels))


if __name__ == "__main__":
    main()
