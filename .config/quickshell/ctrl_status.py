#!/usr/bin/env python3
import json
import subprocess


def run(cmd):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=2).strip()
    except Exception:
        return ""


def main():
    wifi = run(["nmcli", "radio", "wifi"]) == "enabled"
    active_conns = run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"]).splitlines()
    ssid = "OFF" if not wifi else "NONE"
    hotspot = False
    for line in active_conns:
        parts = line.split(":")
        if len(parts) >= 2 and parts[1] == "802-11-wireless":
            if parts[0].lower() == "hotspot":
                hotspot = True
                ssid = "HOTSPOT"
            else:
                ssid = parts[0][:16]

    bt_out = run(["bluetoothctl", "show"])
    bt = "Powered: yes" in bt_out

    vol_out = run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
    vol_muted = "MUTED" in vol_out
    try:
        vol = int(round(float(vol_out.split()[1]) * 100))
    except Exception:
        vol = 0

    mic_out = run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"])
    mic_muted = "MUTED" in mic_out

    try:
        cur = int(open("/sys/class/backlight/amdgpu_bl1/brightness").read().strip())
        mx = int(open("/sys/class/backlight/amdgpu_bl1/max_brightness").read().strip())
        brt = int(round(cur * 100.0 / mx))
    except Exception:
        brt = 0

    prof_raw = run(["powerprofilesctl", "get"])
    prof_map = {"power-saver": "SAVER", "balanced": "BAL", "performance": "PERF"}
    profile = prof_map.get(prof_raw, prof_raw.upper()[:5] or "BAL")

    print(json.dumps({
        "wifi": wifi,
        "ssid": ssid,
        "bt": bt,
        "hotspot": hotspot,
        "vol": vol,
        "vol_muted": vol_muted,
        "mic_muted": mic_muted,
        "brt": brt,
        "profile": profile,
    }))


if __name__ == "__main__":
    main()
