#!/usr/bin/env python3
import glob
import json
import os
import shutil
import subprocess

CPU_STATE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "qs-cpu-stat")


def niri_env():
    env = os.environ.copy()
    sock = env.get("NIRI_SOCKET", "")
    if not sock or not os.path.exists(sock):
        uid = os.getuid()
        socks = sorted(glob.glob(f"/run/user/{uid}/niri.*.sock"), key=os.path.getmtime, reverse=True)
        if socks:
            env["NIRI_SOCKET"] = socks[0]
    return env


def run(cmd):
    try:
        return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=1.5).strip()
    except Exception:
        return ""


def get_niri():
    ws_label = "1"
    min_count = 0
    try:
        env = niri_env()
        workspaces = json.loads(subprocess.check_output(["niri", "msg", "--json", "workspaces"], text=True, env=env, timeout=2))
        windows = json.loads(subprocess.check_output(["niri", "msg", "--json", "windows"], text=True, env=env, timeout=2))
        min_id = None
        for w in workspaces:
            if w.get("is_focused"):
                ws_label = "MIN" if w.get("name") == "minimized" else str(w.get("idx", 1))
            if w.get("name") == "minimized":
                min_id = w.get("id")
        if min_id is not None:
            min_count = sum(1 for win in windows if win.get("workspace_id") == min_id)
    except Exception:
        pass
    return ws_label, min_count


def get_battery():
    base = "/sys/class/power_supply/BAT0"
    try:
        cap = int(open(f"{base}/capacity").read().strip())
        st = open(f"{base}/status").read().strip()
        return f"{cap}%" + ("+" if st == "Charging" else "")
    except Exception:
        return "0%"


def get_cpu():
    try:
        parts = open("/proc/stat").readline().split()[1:]
        vals = [int(x) for x in parts[:8]]
        idle = vals[3] + vals[4]
        total = sum(vals)
        pct = 0
        if os.path.exists(CPU_STATE):
            prev_idle, prev_total = map(int, open(CPU_STATE).read().split())
            dt = total - prev_total
            di = idle - prev_idle
            if dt > 0:
                pct = int(round((dt - di) * 100.0 / dt))
        with open(CPU_STATE, "w") as f:
            f.write(f"{idle} {total}")
        return f"{max(0, min(100, pct))}%"
    except Exception:
        return "0%"


def get_gpu():
    nv_status = None
    amd_busy = None
    for dev in sorted(glob.glob("/sys/class/drm/card[0-9]/device")):
        try:
            vendor = open(f"{dev}/vendor").read().strip().lower()
        except Exception:
            continue
        if vendor == "0x10de":
            try:
                nv_status = open(f"{dev}/power/runtime_status").read().strip()
            except Exception:
                nv_status = "active"
        elif vendor == "0x1002":
            try:
                amd_busy = int(open(f"{dev}/gpu_busy_percent").read().strip())
            except Exception:
                pass
    if nv_status == "active":
        out = run(["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"])
        if out:
            parts = [p.strip() for p in out.splitlines()[0].split(",")]
            if len(parts) >= 2:
                return f"NV {parts[0]}% {parts[1]}C"
            return f"NV {parts[0]}%"
    if amd_busy is not None:
        return f"IGPU {amd_busy}%"
    return "SLEEP" if nv_status == "suspended" else "N/A"


def get_mem():
    try:
        info = {}
        with open("/proc/meminfo") as f:
            for line in f:
                k, v = line.split(":", 1)
                info[k] = int(v.strip().split()[0])
        used_kb = info.get("MemTotal", 0) - info.get("MemAvailable", 0)
        return f"{used_kb / 1048576:.1f}G"
    except Exception:
        return "0.0G"


def get_temp():
    # Prefer k10temp (AMD Ryzen CPU) or acpitz/thermal_zone0
    for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        try:
            name = open(f"{hw}/name").read().strip()
            if name in ("k10temp", "coretemp", "asus-ec-sensors"):
                t = int(open(f"{hw}/temp1_input").read().strip()) // 1000
                return f"{t}C"
        except Exception:
            pass
    for tz in sorted(glob.glob("/sys/class/thermal/thermal_zone*/temp")):
        try:
            t = int(open(tz).read().strip()) // 1000
            if 10 < t < 120:
                return f"{t}C"
        except Exception:
            pass
    return "--C"


def get_disk():
    try:
        u = shutil.disk_usage("/")
        pct = int(round(u.used * 100.0 / u.total))
        return f"{pct}%"
    except Exception:
        return "0%"


def get_net():
    out = run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"])
    for line in out.splitlines():
        parts = line.split(":")
        if len(parts) >= 2 and parts[1] == "802-11-wireless":
            return parts[0][:12].upper()
    return "OFF"


def get_vol():
    out = run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
    if "MUTED" in out:
        return "MUTE"
    try:
        return f"{int(round(float(out.split()[1]) * 100))}%"
    except Exception:
        return "0%"


def get_brt():
    try:
        cur = int(open("/sys/class/backlight/amdgpu_bl1/brightness").read().strip())
        mx = int(open("/sys/class/backlight/amdgpu_bl1/max_brightness").read().strip())
        return f"{int(round(cur * 100.0 / mx))}%"
    except Exception:
        return "0%"


def get_pwr():
    raw = run(["powerprofilesctl", "get"])
    return {"power-saver": "SAVER", "balanced": "BAL", "performance": "PERF"}.get(raw, raw.upper()[:5] or "BAL")


def get_audio_sink():
    try:
        sinks = json.loads(subprocess.check_output(["pactl", "-f", "json", "list", "sinks"], text=True, stderr=subprocess.DEVNULL, timeout=1.5))
        default = run(["pactl", "get-default-sink"])
        for s in sinks:
            if s.get("name") == default:
                desc = s.get("description") or "AUDIO"
                for junk in ("HD Audio Controller ", "Analog Stereo", "Digital Stereo (HDMI)", "High Definition Audio Controller "):
                    desc = desc.replace(junk, "").strip()
                desc = " ".join(desc.split())
                return (desc[:22] or "SPEAKERS").upper()
    except Exception:
        pass
    return "DEFAULT"


def get_media():
    try:
        st = run(["playerctl", "status"])
        if st in ("Playing", "Paused"):
            meta = run(["playerctl", "metadata", "--format", "{{title}} - {{artist}}"]).strip(" -")
            if len(meta) > 38:
                meta = meta[:37] + "…"
            return True, ("PLAY" if st == "Playing" else "PAUSE"), (meta or "MEDIA")
    except Exception:
        pass
    return False, "", ""


def main():
    ws, min_c = get_niri()
    m_act, m_st, m_txt = get_media()
    metrics = {
        "BAT": get_battery(),
        "CPU": get_cpu(),
        "GPU": get_gpu(),
        "MEM": get_mem(),
        "TEMP": get_temp(),
        "DISK": get_disk(),
        "NET": get_net(),
        "VOL": get_vol(),
        "BRT": get_brt(),
        "PWR": get_pwr(),
    }
    print(json.dumps({
        "ws": ws,
        "min": min_c,
        "metrics": metrics,
        "media_active": m_act,
        "media_status": m_st,
        "media_text": m_txt,
        "audio_sink": get_audio_sink(),
    }))


if __name__ == "__main__":
    main()
