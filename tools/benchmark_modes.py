"""Compare 1080p Low drive traces on Windows. Run modes sequentially on an idle PC."""
import argparse
import csv
import ctypes
from ctypes import wintypes
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]


class ProcessMemory(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("faults", wintypes.DWORD),
                ("peak", ctypes.c_size_t), ("working", ctypes.c_size_t),
                ("other", ctypes.c_size_t * 6)]


def memory_sample(pid):
    kernel = ctypes.windll.kernel32
    kernel.OpenProcess.restype = wintypes.HANDLE
    handle = kernel.OpenProcess(0x0400 | 0x0010, False, pid)  # query information, read memory
    if not handle:
        return None
    try:
        data = ProcessMemory()
        data.cb = ctypes.sizeof(data)
        if ctypes.windll.psapi.GetProcessMemoryInfo(wintypes.HANDLE(handle), ctypes.byref(data), data.cb):
            return data.working, data.peak
    finally:
        kernel.CloseHandle(wintypes.HANDLE(handle))


def game_window(pid, move=False):
    """Observe the benchmark's own window. SW_HIDE is only a startup request."""
    user = ctypes.windll.user32
    status = {}

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def inspect(handle, _):
        owner = wintypes.DWORD()
        hwnd = wintypes.HWND(handle)
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value != pid:
            return True
        rect = wintypes.RECT()
        if not user.GetWindowRect(hwnd, ctypes.byref(rect)) or rect.right - rect.left < 800:
            return True
        if move and user.MonitorFromWindow(hwnd, 0):
            # Godot may clamp a negative --position to the monitor origin.
            # Move only this run's window and preserve size, focus and Z order.
            left = user.GetSystemMetrics(76) - (rect.right - rect.left) - 64
            user.SetWindowPos(hwnd, 0, left, rect.top, 0, 0, 0x0001 | 0x0004 | 0x0010)
            user.GetWindowRect(hwnd, ctypes.byref(rect))
        status.update(rect=[rect.left, rect.top, rect.right, rect.bottom],
                      visible=bool(user.IsWindowVisible(hwnd)), minimized=bool(user.IsIconic(hwnd)),
                      on_monitor=bool(user.MonitorFromWindow(hwnd, 0)))
        return False

    user.EnumWindows(inspect, 0)
    return status


def metrics(rows):
    frames = sorted(float(row["frame_ms"]) for row in rows)
    stats = {f"p{p}_ms": frames[math.ceil(p * len(frames) / 100) - 1] for p in (50, 95, 99)}
    for stage in ("draw_ms", "wait_ms", "physics_ms"):
        if stage in rows[0]:
            samples = sorted(float(row[stage]) for row in rows)
            stats["p95_" + stage] = samples[math.ceil(.95 * len(samples)) - 1]
    return dict(frames=len(frames), over_22=sum(ms > 22 for ms in frames),
                max_ms=frames[-1], **stats)


def drive(executable, editor, mode, seconds, output, cap):
    name = f"{'source' if editor else 'exe'}-{mode}-{seconds}s-{cap or 'project'}fps"
    log = output / (name + ".log")
    command = [str(executable), "--resolution", "1920x1080", "--disable-vsync",
               "--audio-driver", "Dummy", "--log-file", str(log)]
    if cap:
        command.extend(["--max-fps", str(cap)])
    startup = subprocess.STARTUPINFO()
    if mode == "hidden":
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
    if mode != "visible":
        command.extend(["--position", "-3200,-3200"])
    if editor:
        command.extend(["--path", str(ROOT), "--script", "res://tests/driving_bench.gd", "--"])
    else:
        command.extend(["--", "--benchmark=drive"])
    command.extend(["--seed=107", "--trace", f"--seconds={seconds}"])
    print(name, flush=True)
    with tempfile.TemporaryDirectory(prefix="roadward-modes-") as temp:
        env = dict(os.environ, APPDATA=temp, LOCALAPPDATA=temp)
        with subprocess.Popen(command, cwd=ROOT if editor else executable.parent, env=env,
                              startupinfo=startup, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT) as child:
            start = time.monotonic()
            deadline = start + seconds + 120
            windows = []
            memory = []
            try:
                while child.poll() is None:
                    if time.monotonic() > deadline:
                        raise TimeoutError(name)
                    try:
                        child.wait(timeout=1)
                    except subprocess.TimeoutExpired:
                        sample = game_window(child.pid, mode == "offscreen" and not windows)
                        if sample and (not windows or sample != windows[-1]):
                            windows.append(sample)
                        usage = memory_sample(child.pid)
                        if usage:
                            memory.append((round(time.monotonic() - start, 3), *usage))
            finally:
                if child.poll() is None:
                    child.kill()
            if child.returncode:
                raise RuntimeError(f"Drive exited with {child.returncode}, see {log}")
        text = log.read_text(encoding="utf-8-sig")
        if "scenario PASS" not in text or "ERROR:" in text or "leaked at exit" in text:
            raise RuntimeError(f"Drive failed, see {log}")
        source, = Path(temp).rglob("frames-*.csv")
        trace = output / (name + ".csv")
        shutil.copyfile(source, trace)
    with trace.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    result = dict(name=name, metres=float(rows[-1]["metres"]), windows=windows, **metrics(rows))
    if memory:
        with (output / (name + "-memory.csv")).open("w", newline="", encoding="utf-8") as file:
            writer = csv.writer(file)
            writer.writerow(["elapsed_s", "working_set_bytes", "peak_bytes"])
            writer.writerows(memory)
        result["peak_bytes"] = max(row[2] for row in memory)
    streaming = [row for row in rows if row["streaming"] == "1"]
    if streaming:
        result["stream"] = metrics(streaming)
    ordinary = [row for row in rows if row["streaming"] == "0"]
    if ordinary:
        result["ordinary"] = metrics(ordinary)
    for focused, label in (("1", "foreground"), ("0", "background")):
        subset = [row for row in rows if row.get("focused") == focused]
        if subset:
            result[label] = metrics(subset)
    result["display"] = re.findall(r"^(?:Drive display|Window position|Focused frames|Drive metres|Main queue).*$",
                                    text, re.MULTILINE)
    print(json.dumps(result), flush=True)
    (output / (name + ".json")).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--game", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--cap", type=int, help="Override the project frame cap")
    parser.add_argument("--mode", choices=("visible", "position", "offscreen", "hidden"), action="append",
                        help="visible uses defaults, position requests -3200,-3200, offscreen also moves "
                             "the window, hidden requests SW_HIDE. Use the GUI executable for window tracking.")
    args = parser.parse_args()
    if os.name != "nt" or not (args.game or args.godot):
        parser.error("Use Windows and supply --game and/or --godot")
    if not 5 <= args.seconds <= 1800 or (args.cap is not None and args.cap < 1):
        parser.error("Expected 5–1800 seconds and a positive frame cap")
    args.output.mkdir(parents=True, exist_ok=True)
    for engine, source in ((args.godot, True), (args.game, False)):
        if engine:
            for window in args.mode or ["position", "hidden"]:
                drive(engine.resolve(strict=True), source, window, args.seconds, args.output.resolve(), args.cap)
