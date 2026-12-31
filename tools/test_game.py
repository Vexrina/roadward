"""Run Roadward feature suites with an independent timeout per engine process."""
import argparse
import json
import time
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
          "junction_coverage", "chunk_seams", "stream_queue", "multiseed_drive", "stream_bench", "coop_resume", "audio_gallery",
          "audio_07", "voice_07", "appearance_07", "appearance_network_07", "pose_buffer_07", "passengers_07", "vehicle_07", "quick_belt", "cooking_stages",
          "resident_motion", "horizon_drive", "companion", "lay_bys_07", "world_routes_07", "passenger_walk_07",
          "turnout_drive_07", "north_07", "north_trip_07", "north_network_07", "network_report_07", "fireside_07", "vehicle_care_07",
          "north_gallery_07", "scenic_drive_07", "siphon_07", "roadside_models_07", "wagon_07", "passenger_pour_07",
          "wildlife_impact_07", "wildlife_network_07")
RENDER_ONLY = ("roadside_decor", "junction_views", "driver_spawn", "map_budget", "driving_bench", "prival_entry_bench",
               "vehicle_cockpit_07", "cabin_render")

GRAPHICAL = RENDER_ONLY + ("stream_bench", "lighting/seasons", "road_wear", "field_trip", "gameplay",
                           "camp_drive", "branch_trip", "district_drive", "regional_drive", "radial_trip",
                           "audio_07", "voice_07", "appearance_07", "appearance_network_07",
                           "vehicle_07", "wagon_07", "quick_belt", "cooking_stages", "resident_motion",
                           "companion", "lay_bys_07", "horizon_drive", "turnout_drive_07",
                           "north_trip_07", "fireside_07", "vehicle_care_07", "north_gallery_07", "siphon_07", "roadside_models_07",
                           "passenger_pour_07", "wildlife_impact_07")


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--graphics-only", action="store_true", help="Run all suites with rendering, including standalone graphics checks")
    parser.add_argument("--report", type=Path, help="Save a JSON summary without paths, account details or game logs")
    parser.add_argument("--offscreen", action="store_true", help="Render outside the primary screen with dummy audio")
    parser.add_argument("--suite", action="append", choices=SUITES + RENDER_ONLY, help="Run one suite. Repeat to combine.")
    args = parser.parse_args()
    if args.graphics_only:
        args.render = True
        if args.suite and not set(args.suite).issubset(GRAPHICAL):
            parser.error("--graphics-only only accepts suites with rendering")
    suites = args.suite or (GRAPHICAL if args.graphics_only else SUITES)
    records = []
    if not args.render and set(suites).intersection(RENDER_ONLY):
        parser.error("Use --render for graphics-only suites")
    failed = []
    with tempfile.TemporaryDirectory(prefix="roadward-tests-") as logs:
        for name in suites:
            rendered = args.render and name in GRAPHICAL
            mode = [] if rendered else ["--headless"]
            if args.offscreen and not mode:
                mode.extend(["--position", "-3200,-3200", "--audio-driver", "Dummy"])
            if name in ("stream_bench", "driving_bench", "prival_entry_bench") and args.render:
                mode.extend(["--disable-vsync", "--resolution", "1920x1080"])
            if name == "cabin_render":
                mode.extend(["--fixed-fps", "90"])
            timeout = {"multiseed_drive": 1200, "driving_bench": 420}.get(name, 180)
            log = Path(logs) / (name.replace("/", "-") + ".log")
            command = [str(args.godot.resolve()), *mode, "--path", str(ROOT),
                       "--log-file", str(log),
                       "--script", f"res://tests/{name}.gd"]
            if name == "coop_resume":
                command.extend(["--", "--playtest"])
            if name == "network_report_07":
                command.extend(["--", "--network-report"])
            if rendered and name in ("appearance_07", "appearance_network_07", "vehicle_care_07", "siphon_07", "voice_07", "passenger_pour_07"):
                command.extend(["--", "--screenshots"])
            if rendered and name in ("lay_bys_07", "horizon_drive", "north_trip_07", "north_gallery_07", "wildlife_impact_07"):
                command.extend(["--", "--capture"])
            if rendered and name == "wildlife_impact_07":
                command.append("--sample-sfx")
            record = {"suite": name, "rendered": rendered}
            records.append(record)
            start = time.monotonic()
            try:
                output = subprocess.run(command, capture_output=True, timeout=timeout)
            except subprocess.TimeoutExpired:
                # The per-suite log is temporary. Keep the final engine diagnostics
                # in stdout if an exception left the scene running until timeout.
                if log.exists():
                    tail = log.read_text(encoding="utf-8", errors="replace").splitlines()[-24:]
                    print("\n".join(tail), flush=True)
                record.update(status="timeout", seconds=round(time.monotonic() - start, 2))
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
            record.update(status="failed" if output.returncode or errors else "passed",
                          seconds=round(time.monotonic() - start, 2), errors=len(errors))
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps({"total": len(records), "failed": failed, "tests": records},
                                          ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if failed:
        raise SystemExit("Failed suites: " + ", ".join(failed))

if __name__ == "__main__":
    main()
