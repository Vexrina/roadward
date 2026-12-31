"""Accelerated route check. Optional short wall-clock measurements run separately."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
DRIVER = "fast_drive_07.gd"


def simulate(editor, game, seconds, crew, temp):
    profile = temp / "user"
    profile.mkdir()
    env = dict(os.environ, APPDATA=str(profile), LOCALAPPDATA=str(profile),
               XDG_CONFIG_HOME=str(profile), XDG_DATA_HOME=str(profile))
    command = [str(editor), "--headless", "--fixed-fps", "30",
               "--quit-after", str((seconds + 40) * 30),
               "--log-file", str(temp / "engine.log")]
    cwd = ROOT
    if game:
        # The release template does not run extra scripts. Load its embedded
        # PCK with the editor, with only the external test driver in scope.
        cwd = temp / "pack"
        tests = cwd / "tests"
        tests.mkdir(parents=True)
        for name in (DRIVER, "driving_bench.gd", "camp_drive.gd"):
            shutil.copyfile(ROOT / "tests" / name, tests / name)
        steam = cwd / "native/steam"
        steam.mkdir(parents=True)
        debug_dll = "libgodotsteam.windows.template_debug.x86_64.dll"
        shutil.copyfile(ROOT / "native/steam" / debug_dll, steam / debug_dll)
        shutil.copyfile(game.parent / "steam_api64.dll", steam / "steam_api64.dll")
        command += ["--main-pack", str(game), "--script", str(tests / DRIVER)]
    else:
        command += ["--path", str(ROOT), "--script", "res://tests/" + DRIVER]
    command += ["--", "--seconds=" + str(seconds)]
    if crew:
        command.append("--crew")

    start = time.monotonic()
    run = subprocess.run(command, cwd=cwd, env=env, stdout=subprocess.DEVNULL,
                         stderr=subprocess.STDOUT, timeout=max(90, seconds + 30))
    elapsed = time.monotonic() - start
    log = temp / "engine.log"
    lines = log.read_text(encoding="utf-8-sig", errors="replace").splitlines() if log.exists() else []
    results = [line.partition(" ")[2] for line in lines if line.startswith("SIMULATION ")]
    if run.returncode or len(results) != 1 or any("ERROR:" in line or "leaked at exit" in line for line in lines):
        tail = [line for line in lines if "SteamID" not in line][-18:]
        raise RuntimeError(f"Simulation failed (exit {run.returncode})\n" + "\n".join(tail))
    report = json.loads(results[0])
    if (not report["passed"] or report["mode"] != "simulation" or report["players"] != (4 if crew else 1)
            or report["simulated_seconds"] != seconds or report["ticks"] != seconds * report["physics_hz"]):
        raise RuntimeError(f"Incomplete simulation: {report}")
    report["run_seconds_with_startup"] = round(elapsed, 3)
    report["content"] = "packed" if game else "source"
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True, help="Godot editor, preferably the console executable")
    parser.add_argument("--game", type=Path, help="Use an extracted Windows EXE as the source of game resources")
    parser.add_argument("--seconds", type=int, default=1200, help="Simulated time, 5 to 1800 seconds")
    parser.add_argument("--solo", action="store_true", help="Drive without the three loopback passengers")
    parser.add_argument("--output", type=Path, help="Directory for simulation.json and optional real measurements")
    parser.add_argument("--real-seconds", type=int, default=0,
                        help="Also run a visible 60 FPS drive and delayed ENet crew in real time (5 to 60 s each)")
    args = parser.parse_args()
    if not 5 <= args.seconds <= 1800:
        parser.error("--seconds must be 5 to 1800")
    if args.real_seconds and (not 5 <= args.real_seconds <= 60 or not args.game or not args.output or os.name != "nt"):
        parser.error("--real-seconds requires Windows, --game, --output and a duration between 5 and 60")
    editor = args.godot.resolve(strict=True)
    game = args.game.resolve(strict=True) if args.game else None
    if args.output:
        args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="roadward-fast-") as directory:
        print(f"Simulating {args.seconds} s. No real-time performance or endurance claims.", flush=True)
        result = simulate(editor, game, args.seconds, not args.solo, Path(directory))
    text = json.dumps(result, indent=2)
    print(text, flush=True)
    if args.output:
        (args.output / "simulation.json").write_text(text + "\n", encoding="utf-8")
    if args.real_seconds:
        # Each benchmark creates its own isolated profiles. No shared ports
        # or parallel measurement workloads, no simulated seconds in CSVs.
        output = args.output.resolve()
        common = ["--game", str(game), "--seconds", str(args.real_seconds)]
        for name, options in [
                ("benchmark_modes", ["--mode", "visible", "--cap", "60", "--output", str(output/"modes")]),
                ("benchmark_network", ["--crew", "--delayed", "--offscreen", "--output", str(output/"crew.json"),
                                       "--reports", str(output/"crew")])]:
            subprocess.run([sys.executable, "-X", "utf8", str(ROOT/"tools"/(name+".py")), *common, *options], check=True)


if __name__ == "__main__":
    main()
