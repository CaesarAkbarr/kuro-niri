#!/usr/bin/env python3
import math
import struct
import subprocess
import sys
import time

RATE = 16000
CHUNK = 512  # ~32ms (~31fps), we emit ~20fps
BANDS = [60, 110, 180, 300, 480, 750, 1150, 1750, 2600, 3800, 5200, 7000]
COEFFS = [2.0 * math.cos(2.0 * math.pi * f / RATE) for f in BANDS]
WINDOW = [0.5 - 0.5 * math.cos(2.0 * math.pi * i / (CHUNK - 1)) for i in range(CHUNK)]


def compute_bands(samples):
    vals = []
    n = len(samples)
    ws = [samples[i] * WINDOW[i] for i in range(n)]
    for idx, coeff in enumerate(COEFFS):
        s0 = 0.0
        s1 = 0.0
        s2 = 0.0
        for x in ws:
            s0 = x + coeff * s1 - s2
            s2 = s1
            s1 = s0
        power = s1 * s1 + s2 * s2 - coeff * s1 * s2
        mag = math.sqrt(max(0.0, power)) / (n * 900.0)
        # Mild high-frequency boost so treble bars stay lively
        mag *= (1.0 + idx * 0.16)
        v = min(1.0, math.log1p(mag * 4.5) / math.log1p(4.5))
        vals.append(v)
    return vals


def main():
    smooth = [0.0] * len(BANDS)
    while True:
        proc = None
        try:
            proc = subprocess.Popen(
                [
                    "parec",
                    "--raw",
                    f"--rate={RATE}",
                    "--channels=1",
                    "--format=s16le",
                    "--latency-msec=40",
                    "--device=@DEFAULT_MONITOR@",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )
            nbytes = CHUNK * 2
            last_emit = 0.0
            while True:
                buf = proc.stdout.read(nbytes)
                if not buf or len(buf) < nbytes:
                    break
                now = time.monotonic()
                if now - last_emit < 0.045:
                    continue
                last_emit = now
                samples = struct.unpack(f"<{CHUNK}h", buf)
                raw = compute_bands(samples)
                for i, v in enumerate(raw):
                    if v > smooth[i]:
                        smooth[i] = smooth[i] * 0.35 + v * 0.65
                    else:
                        smooth[i] = smooth[i] * 0.68 + v * 0.32
                print(",".join(f"{x:.2f}" for x in smooth), flush=True)
        except Exception:
            pass
        finally:
            if proc:
                try:
                    proc.terminate()
                except Exception:
                    pass
        time.sleep(0.5)


if __name__ == "__main__":
    main()
