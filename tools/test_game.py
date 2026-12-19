"""Run Roadward feature suites with an independent timeout per engine process."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
SUITES = ("field_items", "interaction_input", "field_menu_test", "field_trip", "journey_test", "vehicle_test", "camera_test", "world_streaming", "stop_test", "network",
          "gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip",
          "driver_pose", "driver_interaction_06", "driver_hill", "junction_profile", "junction_drive", "region_sampler",
          "ecotone_drive", "weather_model", "braking_weather", "front_trip",
          "junction_lanes", "junction_maneuvers", "stop_layout", "stop_loot", "stop_network",
          "prival_modes", "prival_act", "prival_waybill", "prival_town_test", "needs_sleep", "roadside_sleep",
          "item_inventory", "regions_people_06", "seasonal_regions_06", "living_world_06", "road_wear", "localization_06", "vehicle_06", "lighting/seasons",
          "junction_coverage", "chunk_seams", "stream_queue", "multiseed_drive", "stream_bench", "coop_resume", "audio_gallery")
RENDER_ONLY = ("roadside_decor", "junction_views", "driver_spawn", "map_budget", "driving_bench", "prival_entry_bench")

def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--suite", action="append", choices=SUITES + RENDER_ONLY, help="Run one suite. Repeat to combine.")
    args = parser.parse_args()
    suites = args.suite or SUITES
    if not args.render and set(suites).intersection(RENDER_ONLY):
        parser.error("Use --render for graphics-only suites")
    failed = []
    with tempfile.TemporaryDirectory(prefix="roadward-tests-") as logs:
        for name in suites:
            mode = [] if args.render and name in RENDER_ONLY + ("stream_bench", "lighting/seasons", "road_wear", "field_trip", "gameplay", "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip") else ["--headless"]
            if name in ("stream_bench", "driving_bench", "prival_entry_bench") and args.render:
                mode.extend(["--disable-vsync", "--resolution", "1920x1080"])
            timeout = {"multiseed_drive": 1200, "driving_bench": 420}.get(name, 180)
            command = [str(args.godot.resolve()), *mode, "--path", str(ROOT),
                       "--log-file", str(Path(logs) / (name.replace("/", "-") + ".log")),
                       "--script", f"res://tests/{name}.gd"]
            if name == "coop_resume":
                command.extend(["--", "--playtest"])
            try:
                output = subprocess.run(command, capture_output=True, timeout=timeout)
            except subprocess.TimeoutExpired:
                print(f"{name}: timed out after {timeout} s", flush=True)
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
