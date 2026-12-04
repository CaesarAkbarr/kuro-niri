# niri-monochrome-dots

Ultra-lightweight 1-bit monochrome dithered **Niri** Wayland desktop on **Nobara 44** (ASUS ROG Strix G513RM).

## Components
- **WM:** `niri` (`~/.config/niri/config.kdl`) — 1px monochrome borders, 0px corners, `prefer-no-csd`, dedicated `desktop` & `minimized` workspaces
- **Desktop Widgets & OSD:** `quickshell` (`~/.config/quickshell/`) — bottom-layer clock + 20-week GitHub heatmap + overlay 1-bit OSD for volume, mic, brightness, capslock, media, minimize, show-desktop, and wallpaper swaps
- **Terminal & Launcher:** `foot` + `fuzzel`
- **Wallpaper Pipeline:** `swaybg` + `ImageMagick` (`set-dither-wall <image> [bayer|floyd]`)

## Restore
```bash
git clone https://github.com/CaesarAkbarr/niri-monochrome-dots.git
cd niri-monochrome-dots
./install.sh
```

## Key Shortcuts (`Mod` = Super)
- `Mod+T` / `Mod+D` / `Mod+Q`: `foot` / `fuzzel` / close window
- `Mod+M` / `Mod+Shift+M`: minimize window / restore minimized window (fuzzel picker if multiple)
- `Mod+Shift+D`: autohide everything (show desktop toggle)
- `M1` / `M2` / `M3`: volume down / up / mic mute (with OSD)
- `Fn+F7` / `Fn+F8`: brightness down / up (with OSD)
- `Print` / `Mod+Shift+S`: interactive screenshot
- `Mod+Shift+E`: quit niri
