#!/usr/bin/env python3
import glob
import json
import os
import subprocess
import sys
import time

STATE_DIR = os.environ.get("XDG_RUNTIME_DIR", "/tmp")


def niri_env():
    env = os.environ.copy()
    sock = env.get("NIRI_SOCKET", "")
    if not sock or not os.path.exists(sock):
        socks = sorted(glob.glob(f"/run/user/{os.getuid()}/niri.*.sock"), key=os.path.getmtime, reverse=True)
        if socks:
            env["NIRI_SOCKET"] = socks[0]
    return env


def niri_json(*args):
    try:
        out = subprocess.check_output(["niri", "msg", "--json", *args], text=True, env=niri_env(), timeout=2)
        return json.loads(out)
    except Exception:
        return None


def niri_action(*args):
    subprocess.run(["niri", "msg", "action", *args], env=niri_env(), check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def prune_autohide_state(wid: int):
    for path in glob.glob(os.path.join(STATE_DIR, "niri-autohide-*.json")):
        try:
            ids = json.load(open(path, encoding="utf-8"))
            if isinstance(ids, list) and wid in ids:
                ids = [x for x in ids if x != wid]
                if ids:
                    with open(path, "w", encoding="utf-8") as f:
                        json.dump(ids, f)
                else:
                    os.remove(path)
        except Exception:
            pass


def main():
    min_ws_id = None
    ws_by_id = {}
    win_ws = {}
    last_normal_idx = "1"
    last_rescue = 0.0

    def rescue():
        nonlocal last_rescue
        now = time.monotonic()
        if now - last_rescue < 0.25:
            return
        workspaces = niri_json("workspaces")
        if not workspaces:
            return
        min_ws = next((w for w in workspaces if w.get("name") == "minimized"), None)
        focused_ws = next((w for w in workspaces if w.get("is_focused")), None)
        if not min_ws:
            return
        fwin = niri_json("focused-window")
        on_min_ws = focused_ws and focused_ws.get("id") == min_ws["id"]
        win_on_min = fwin and fwin.get("workspace_id") == min_ws["id"]
        if not on_min_ws and not win_on_min:
            return

        target = last_normal_idx
        if target == str(min_ws.get("idx")):
            target = "1"

        last_rescue = now
        if win_on_min:
            wid = fwin["id"]
            label = (fwin.get("app_id") or fwin.get("title") or "WINDOW")[:24].upper()
            niri_action("move-window-to-workspace", "--window-id", str(wid), "--focus", "true", target)
            niri_action("focus-window", "--id", str(wid))
            prune_autohide_state(wid)
            print(f"RESTORED\t{label}", flush=True)
        elif on_min_ws:
            niri_action("focus-workspace", target)
            print("REFRESH", flush=True)

    while True:
        proc = None
        try:
            proc = subprocess.Popen(
                ["niri", "msg", "--json", "event-stream"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                env=niri_env(),
                bufsize=1,
            )
            for line in proc.stdout:
                line = line.strip()
                if not line:
                    continue
                try:
                    ev = json.loads(line)
                except Exception:
                    continue

                if "WorkspacesChanged" in ev:
                    ws_by_id.clear()
                    for w in ev["WorkspacesChanged"].get("workspaces", []):
                        ws_by_id[w["id"]] = w
                        if w.get("name") == "minimized":
                            min_ws_id = w["id"]
                        elif w.get("is_focused"):
                            last_normal_idx = str(w.get("idx", 1))
                elif "WorkspaceActivated" in ev:
                    info = ev["WorkspaceActivated"]
                    if info.get("focused"):
                        wid = info.get("id")
                        if min_ws_id is not None and wid == min_ws_id:
                            rescue()
                        elif wid in ws_by_id and ws_by_id[wid].get("name") != "minimized":
                            last_normal_idx = str(ws_by_id[wid].get("idx", 1))
                elif "WindowsChanged" in ev:
                    win_ws.clear()
                    for w in ev["WindowsChanged"].get("windows", []):
                        win_ws[w["id"]] = w.get("workspace_id")
                elif "WindowOpenedOrChanged" in ev:
                    w = ev["WindowOpenedOrChanged"].get("window", {})
                    if "id" in w:
                        win_ws[w["id"]] = w.get("workspace_id")
                        if w.get("is_focused") and min_ws_id is not None and w.get("workspace_id") == min_ws_id:
                            rescue()
                elif "WindowClosed" in ev:
                    wid = ev["WindowClosed"].get("id")
                    win_ws.pop(wid, None)
                elif "WindowFocusChanged" in ev:
                    wid = ev["WindowFocusChanged"].get("id")
                    if wid is not None and min_ws_id is not None and win_ws.get(wid) == min_ws_id:
                        rescue()
        except Exception:
            pass
        finally:
            if proc:
                try:
                    proc.terminate()
                except Exception:
                    pass
        time.sleep(1.0)


if __name__ == "__main__":
    main()
