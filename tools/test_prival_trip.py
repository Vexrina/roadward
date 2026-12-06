"""Run Prival in two Godot processes and assemble the captured handover at 12 FPS."""
import argparse
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / "prival"
WIDTH, HEIGHT, FPS = 960, 540, 12


def chunk(name, data):
    return name + struct.pack("<I", len(data)) + data + bytes(len(data) % 2)


def make_clip():
    frames = [(OUT / "clip" / f"{i:03}.jpg").read_bytes() for i in range(52)]
    peak = max(map(len, frames))
    avih = struct.pack("<14I", 1_000_000 // FPS, peak * FPS, 0, 0x10,
                       len(frames), 0, 1, peak, WIDTH, HEIGHT, 0, 0, 0, 0)
    strh = struct.pack("<4s4sIHH8I4h", b"vids", b"MJPG", 0, 0, 0,
                       0, 1, FPS, 0, len(frames), peak, 0xFFFFFFFF, 0,
                       0, 0, WIDTH, HEIGHT)
    strf = struct.pack("<IiiHH4sIiiII", 40, WIDTH, HEIGHT, 1, 24, b"MJPG",
                       peak, 0, 0, 0, 0)
    stream = chunk(b"LIST", b"strl" + chunk(b"strh", strh) + chunk(b"strf", strf))
    headers = chunk(b"LIST", b"hdrl" + chunk(b"avih", avih) + stream)
    movie = bytearray(b"movi")
    index = bytearray()
    for jpeg in frames:
        index += struct.pack("<4sIII", b"00dc", 0x10, len(movie), len(jpeg))
        movie += chunk(b"00dc", jpeg)
    (OUT / "crate-handover.avi").write_bytes(
        chunk(b"RIFF", b"AVI " + headers + chunk(b"LIST", movie) + chunk(b"idx1", index))
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--headless", action="store_true")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    for leg in ["arrival", "resume"]:
        log = OUT / f"act-{leg}.log"
        mode = ["--headless"] if args.headless else ["--resolution", f"{WIDTH}x{HEIGHT}"]
        cmd = [str(args.godot.resolve()), "--path", str(ROOT), *mode, "--log-file",
               str(log), "--script", "res://tests/prival_trip.gd"]
        if leg == "resume":
            cmd += ["--", "--resume"]
        subprocess.run(cmd, check=True, timeout=160)
        report = log.read_text(encoding="utf-8")
        if "Prival main-scene route PASS" not in report or "SCRIPT ERROR:" in report:
            raise SystemExit(f"Inspect {log}")
    if not args.headless:
        make_clip()


if __name__ == "__main__":
    main()
