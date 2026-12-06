"""Run the two stop acceptance legs in separate engine processes."""
import argparse
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / "stop-junction"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--headless", action="store_true")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    for leg in ("visit", "resume"):
        mode = ["--headless"] if args.headless else ["--resolution", "960x540"]
        command = [str(args.godot.resolve()), *mode, "--path", str(ROOT),
                   "--log-file", str(OUT / (leg + ".log")), "--script", "res://tests/two_stops_drive.gd"]
        if leg == "resume":
            command.extend(["--", "--resume"])
        subprocess.run(command, check=True, timeout=180)
        report = (OUT / (leg + ".log")).read_text(encoding="utf-8")
        if "Camp driving scenario PASS" not in report or "SCRIPT ERROR:" in report:
            raise SystemExit(f"Inspect {leg}.log")


if __name__ == "__main__":
    main()
