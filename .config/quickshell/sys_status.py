#!/usr/bin/env python3
import json
import os
import subprocess

CPU_STATE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "qs-cpu-stat")


def niri_env():
    env = os.environ.copy()
    sock = env.get("NIRI_SOCKET", "")
    if not sock or not os.path.exists(sock):
        import glob
        uid = os.getuid()
        socks = sorted(glob.glob(f"/run/user/{uid}/niri.*.sock"), key=os.path.getmtime, reverse=True)
        if socks:
            env["NIRI_SOCKET"] = socks[0]
    return env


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
        return cap, st == "Charging"
    except Exception:
        return 0, False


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
        return max(0, min(100, pct))
    except Exception:
        return 0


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


def get_media():
    try:
        st = subprocess.check_output(["playerctl", "status"], text=True, stderr=subprocess.DEVNULL, timeout=1).strip()
        if st in ("Playing", "Paused"):
            meta = subprocess.check_output(
                ["playerctl", "metadata", "--format", "{{title}} - {{artist}}"],
                text=True,
                stderr=subprocess.DEVNULL,
                timeout=1,
            ).strip().strip(" -")
            if len(meta) > 38:
                meta = meta[:37] + "…"
            return True, ("PLAY" if st == "Playing" else "PAUSE"), (meta or "MEDIA")
    except Exception:
        pass
    return False, "", ""


def main():
    ws, min_c = get_niri()
    bat, chg = get_battery()
    cpu = get_cpu()
    mem = get_mem()
    m_act, m_st, m_txt = get_media()
    print(json.dumps({
        "ws": ws,
        "min": min_c,
        "bat": bat,
        "chg": chg,
        "cpu": cpu,
        "mem": mem,
        "media_active": m_act,
        "media_status": m_st,
        "media_text": m_txt,
    }))


if __name__ == "__main__":
    main()
