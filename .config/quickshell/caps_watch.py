#!/usr/bin/env python3
import glob
import time


def read_caps() -> int:
    for path in glob.glob("/sys/class/leds/*::capslock/brightness"):
        try:
            with open(path, "r", encoding="utf-8") as f:
                if f.read().strip() == "1":
                    return 1
        except OSError:
            pass
    return 0


def main() -> None:
    last = read_caps()
    while True:
        time.sleep(0.15)
        cur = read_caps()
        if cur != last:
            last = cur
            print("ON" if cur else "OFF", flush=True)


if __name__ == "__main__":
    main()
