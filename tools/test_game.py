"""Run Roadward feature suites with an independent timeout per engine process."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
SUITES = ("field_items", "interaction_input", "field_menu_test", "field_trip", "journey_test", "vehicle_test", "camera_test", "world_streaming", "stop_test", "network",
          "gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip",
          "driver_pose", "driver_hill", "junction_profile", "junction_drive", "region_sampler",
          "ecotone_drive", "weather_model", "braking_weather", "front_trip",
          "junction_lanes", "junction_maneuvers", "stop_layout", "stop_loot", "stop_network",
          "prival_modes", "prival_act", "prival_waybill", "prival_town_test", "needs_sleep", "roadside_sleep")

def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args()
    failed = []
    with tempfile.TemporaryDirectory(prefix="roadward-tests-") as logs:
        for name in SUITES:
            mode = [] if args.render and name in ("field_trip", "gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip") else ["--headless"]
            command = [str(args.godot.resolve()), *mode, "--path", str(ROOT),
                       "--log-file", str(Path(logs) / f"{name}.log"),
                       "--script", f"res://tests/{name}.gd"]
            try:
                output = subprocess.run(command, capture_output=True, timeout=180)
            except subprocess.TimeoutExpired:
                print(f"{name}: timed out after 180 s", flush=True)
                failed.append(name)
                continue
            report = (output.stdout + output.stderr).decode("utf-8", errors="replace")
            print(f"{name}:\n{report}", flush=True)
            errors = [line for line in report.splitlines()
                      if ("ERROR:" in line and "Failed to read the root certificate store" not in line)
                      or "leaked at exit" in line]
            if output.returncode or errors:
                failed.append(name)
    if failed:
        raise SystemExit("Failed suites: " + ", ".join(failed))

if __name__ == "__main__":
    main()
