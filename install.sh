#!/usr/bin/env bash
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p ~/.config/niri ~/.config/quickshell ~/.config/foot ~/.config/fuzzel ~/.local/bin ~/Pictures/wallpapers ~/Pictures/Screenshots

cp -a "$SRC_DIR/.config/niri/config.kdl" ~/.config/niri/
cp -a "$SRC_DIR/.config/quickshell/." ~/.config/quickshell/
cp -a "$SRC_DIR/.config/foot/foot.ini" ~/.config/foot ~/.config/fuzzel/
cp -a "$SRC_DIR/.config/fuzzel/fuzzel.ini" ~/.config/fuzzel/
cp -a "$SRC_DIR/.local/bin/." ~/.local/bin/
cp -a "$SRC_DIR/Pictures/wallpapers/dither.png" ~/Pictures/wallpapers/

chmod +x ~/.local/bin/set-dither-wall \
         ~/.local/bin/niri-brightness \
         ~/.local/bin/niri-osd \
         ~/.local/bin/niri-minimize \
         ~/.local/bin/niri-show-desktop \
         ~/.config/quickshell/gh_contrib.py \
         ~/.config/quickshell/caps_watch.py \
         ~/.config/quickshell/sys_status.py \
         ~/.config/quickshell/ctrl_status.py \
         ~/.config/quickshell/extract_accent.py \
         ~/.local/bin/niri-toggle \
         ~/.local/bin/niri-wall-picker

niri validate
echo "Installed cleanly. Ensure ~/.local/bin is in your PATH."
