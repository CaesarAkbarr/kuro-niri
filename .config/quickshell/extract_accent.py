#!/usr/bin/env python3
import colorsys
import json
import os
import re
import subprocess
import sys

THEME_PATH = os.path.expanduser("~/.config/quickshell/theme.json")
NIRI_CFG = os.path.expanduser("~/.config/niri/config.kdl")


def clamp(v, lo=0.0, hi=1.0):
    return max(lo, min(hi, v))


def rgb_to_hex(r, g, b):
    return f"#{int(round(r * 255)):02x}{int(round(g * 255)):02x}{int(round(b * 255)):02x}"


def blend(c1, c2, t):
    return tuple(c1[i] * (1 - t) + c2[i] * t for i in range(3))


def extract_color(img_path):
    out = subprocess.check_output(
        ["magick", img_path, "-resize", "64x64!", "-colors", "12", "-depth", "8", "-format", "%c", "histogram:info:-"],
        text=True,
        stderr=subprocess.DEVNULL,
    )
    candidates = []
    for line in out.splitlines():
        m_cnt = re.match(r"\s*(\d+):", line)
        m_hex = re.search(r"#([0-9A-Fa-f]{6})", line)
        if not m_cnt or not m_hex:
            continue
        cnt = int(m_cnt.group(1))
        hx = m_hex.group(1)
        r = int(hx[0:2], 16) / 255.0
        g = int(hx[2:4], 16) / 255.0
        b = int(hx[4:6], 16) / 255.0
        h, l, s = colorsys.rgb_to_hls(r, g, b)
        # Prefer saturated, mid-to-bright colors with meaningful pixel count
        if s >= 0.14 and 0.12 <= l <= 0.90:
            score = (s ** 1.6) * (cnt ** 0.35) * (1.0 - abs(l - 0.58))
            candidates.append((score, h, l, s))

    if not candidates:
        # Monochrome wallpaper -> crisp retro white accent
        return (0.90, 0.90, 0.90), True

    candidates.sort(key=lambda x: x[0], reverse=True)
    _, h, l, s = candidates[0]
    # Lift luminance so accent is always legible on #0d0d0d dark surfaces
    l = clamp(l, 0.56, 0.74)
    s = clamp(s, 0.45, 0.88)
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return (r, g, b), False


def build_theme(img_path):
    rgb, is_mono = extract_color(img_path)
    accent = rgb_to_hex(*rgb)
    bg = (0x14 / 255.0, 0x14 / 255.0, 0x14 / 255.0)
    dim_rgb = blend(bg, rgb, 0.45)
    accent_dim = rgb_to_hex(*dim_rgb)

    # Relative luminance for contrasting text on active accent buttons
    lum = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    accent_fg = "#0d0d0d" if lum > 0.42 else "#f0f0f0"

    if is_mono:
        gh_palette = ["#141414", "#404040", "#737373", "#adadad", "#f0f0f0"]
    else:
        gh_palette = [
            "#141414",
            rgb_to_hex(*blend(bg, rgb, 0.28)),
            rgb_to_hex(*blend(bg, rgb, 0.52)),
            rgb_to_hex(*blend(bg, rgb, 0.76)),
            accent,
        ]

    return {
        "accent": accent,
        "accent_dim": accent_dim,
        "accent_fg": accent_fg,
        "gh_palette": gh_palette,
    }


def update_niri_border(accent_hex):
    if not os.path.exists(NIRI_CFG):
        return
    with open(NIRI_CFG, "r", encoding="utf-8") as f:
        src = f.read()
    new_src, count = re.subn(
        r'(active-color\s+")#[0-9A-Fa-f]{6}(")',
        rf'\g<1>{accent_hex}\g<2>',
        src,
        count=1,
    )
    if count and new_src != src:
        with open(NIRI_CFG, "w", encoding="utf-8") as f:
            f.write(new_src)


FUZZEL_CFG = os.path.expanduser("~/.config/fuzzel/fuzzel.ini")
FOOT_CFG = os.path.expanduser("~/.config/foot/foot.ini")


def update_fuzzel(accent_hex, fg_hex):
    if not os.path.exists(FUZZEL_CFG):
        return
    a = accent_hex.lstrip("#").lower()
    fg = fg_hex.lstrip("#").lower()
    with open(FUZZEL_CFG, "r", encoding="utf-8") as f:
        s = f.read()
    for key, val in [
        ("prompt", f"{a}ff"),
        ("match", f"{a}ff"),
        ("selection", f"{a}ff"),
        ("selection-text", f"{fg}ff"),
        ("selection-match", f"{fg}ff"),
        ("border", f"{a}ff"),
    ]:
        s = re.sub(rf"^({key}=)[0-9a-fA-F]{{8}}$", rf"\g<1>{val}", s, flags=re.M)
    with open(FUZZEL_CFG, "w", encoding="utf-8") as f:
        f.write(s)


def update_foot(accent_hex, fg_hex):
    if not os.path.exists(FOOT_CFG):
        return
    a = accent_hex.lstrip("#").lower()
    fg = fg_hex.lstrip("#").lower()
    with open(FOOT_CFG, "r", encoding="utf-8") as f:
        s = f.read()
    s = re.sub(r"^(cursor=)[0-9a-fA-F]{6}\s+[0-9a-fA-F]{6}$", rf"\g<1>{fg} {a}", s, flags=re.M)
    s = re.sub(r"^(selection-foreground=)[0-9a-fA-F]{6}$", rf"\g<1>{fg}", s, flags=re.M)
    s = re.sub(r"^(selection-background=)[0-9a-fA-F]{6}$", rf"\g<1>{a}", s, flags=re.M)
    with open(FOOT_CFG, "w", encoding="utf-8") as f:
        f.write(s)


ZED_CFG = os.path.expanduser("~/.config/zed/settings.json")
OBSIDIAN_SNIP = "/mnt/data/Backup/Cloud/obsidian/second_brain/.obsidian/snippets/niri-adaptive.css"


def update_zed(accent_hex):
    if not os.path.exists(ZED_CFG):
        return
    a = accent_hex.lower()
    with open(ZED_CFG, "r", encoding="utf-8") as f:
        s = f.read()
    s = re.sub(r'("border\.focused":\s*")#[0-9a-fA-F]{6}ff(")', rf'\g<1>{a}ff\g<2>', s)
    s = re.sub(r'("element\.active":\s*")#[0-9a-fA-F]{6}33(")', rf'\g<1>{a}33\g<2>', s)
    s = re.sub(r'("text\.accent":\s*")#[0-9a-fA-F]{6}ff(")', rf'\g<1>{a}ff\g<2>', s)
    with open(ZED_CFG, "w", encoding="utf-8") as f:
        f.write(s)


def update_obsidian(accent_hex, fg_hex):
    if not os.path.exists(os.path.dirname(OBSIDIAN_SNIP)):
        return
    a = accent_hex.lower()
    r, g, b = int(a[1:3], 16), int(a[3:5], 16), int(a[5:7], 16)
    css = f"""/* Auto-synced with Niri monochrome + adaptive wallpaper accent */
.theme-dark {{
  --background-primary: #0d0d0d;
  --background-primary-alt: #121212;
  --background-secondary: #0d0d0d;
  --background-secondary-alt: #141414;
  --background-modifier-border: #2a2a2a;
  --interactive-accent: {a};
  --interactive-accent-hover: {a};
  --text-accent: {a};
  --text-accent-hover: {a};
  --text-on-accent: {fg_hex};
  --text-selection: rgba({r}, {g}, {b}, 0.28);
}}
"""
    with open(OBSIDIAN_SNIP, "w", encoding="utf-8") as f:
        f.write(css)


def main():
    if len(sys.argv) < 2 or not os.path.exists(sys.argv[1]):
        print("Usage: extract_accent.py <image-path>", file=sys.stderr)
        sys.exit(1)

    theme = build_theme(sys.argv[1])
    with open(THEME_PATH, "w", encoding="utf-8") as f:
        json.dump(theme, f, indent=2)

    update_niri_border(theme["accent"])
    update_fuzzel(theme["accent"], theme["accent_fg"])
    update_foot(theme["accent"], theme["accent_fg"])
    update_zed(theme["accent"])
    update_obsidian(theme["accent"], theme["accent_fg"])
    subprocess.run(["quickshell", "ipc", "call", "theme", "reload"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(theme["accent"])


if __name__ == "__main__":
    main()
