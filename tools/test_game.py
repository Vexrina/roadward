"""Run Roadward feature suites with an independent timeout per engine process."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
SUITES = ("journey_test", "vehicle_test", "world_streaming", "stop_test", "network",
          "gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip")

def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="roadward-tests-") as logs:
        for name in SUITES:
            mode = [] if args.render and name in ("gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip") else ["--headless"]
            command = [str(args.godot.resolve()), *mode, "--path", str(ROOT),
                       "--log-file", str(Path(logs) / f"{name}.log"),
                       "--script", f"res://tests/{name}.gd"]
            output = subprocess.run(command, capture_output=True, timeout=180)
            report = (output.stdout + output.stderr).decode("utf-8", errors="replace")
            print(f"{name}:\n{report}", flush=True)
            errors = [line for line in report.splitlines()
                      if ("ERROR:" in line and "Failed to read the root certificate store" not in line)
                      or "leaked at exit" in line]
            if output.returncode or errors:
                raise SystemExit(1)

if __name__ == "__main__":
    main()
