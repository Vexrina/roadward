"""Measure the same drive on the host alone and on an independent loopback ENet client."""
from __future__ import annotations

import argparse
import csv
import heapq
import json
import os
from pathlib import Path
import random
import select
import socket
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
HOST = ("127.0.0.1", 27846)
DELAY = ("127.0.0.1", 27847)


class SimulatedLink:
    """Only transport the two local benchmark peers. Delay each direction by 50 ms."""

    def __init__(self):
        self.socket = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.socket.bind(DELAY)
        self.client = None
        self.queue = []
        self.random = random.Random(107)
        self.total = self.lost = 0

    def poll(self):
        now = time.monotonic()
        while self.queue and self.queue[0][0] <= now:
            _, _, packet, destination = heapq.heappop(self.queue)
            self.socket.sendto(packet, destination)
        delay = min(.01, max(0, self.queue[0][0]-now)) if self.queue else .01
        if not select.select([self.socket], [], [], delay)[0]:
            return
        try:
            packet, origin = self.socket.recvfrom(65535)
        except ConnectionResetError:  # peer closed at the end of the run
            return
        if origin[0] != HOST[0]:
            return
        if origin != HOST and self.client is None:
            self.client = origin
        if origin not in (HOST, self.client) or self.client is None:
            return
        self.total += 1
        if self.random.random() < .05:
            self.lost += 1
            return
        destination = HOST if origin == self.client else self.client
        heapq.heappush(self.queue, (time.monotonic()+.05, self.total, packet, destination))


def run(args, folder):
    editor = args.godot is not None
    executable = (args.godot or args.game).resolve(strict=True)
    work = ROOT if editor else executable.parent
    children = {}
    link = None

    def start(mode):
        role = "client" if mode.startswith("client") else mode
        profile = folder / mode
        profile.mkdir()
        env = os.environ.copy()
        for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME"):
            env[key] = str(profile)
        command = [str(executable)]
        if editor:
            command += ["--path", str(ROOT)]
        if args.headless or (mode == "server" and not args.crew):
            command += ["--headless", "--max-fps", "60"]
        else:
            command += ["--resolution", "1280x720", "--disable-vsync"]
            if args.offscreen:
                command += ["--position", "-3200,-3200"]
        command += ["--audio-driver", "Dummy", "--log-file", str(folder / (mode+".log"))]
        if editor:
            command += ["--script", "res://tests/network_drive.gd", "--"]
        else:
            command += ["--", "--benchmark=network"]
        command += ["--"+role, f"--seconds={args.seconds}", "--network-report"]
        if args.crew:
            command.append("--crew")
        if mode == "client" and args.delayed:
            command.append("--delayed")
        children[mode] = subprocess.Popen(command, cwd=work, env=env, stdout=subprocess.DEVNULL,
                                          stderr=subprocess.DEVNULL)

    def log(mode):
        path = folder / (mode+".log")
        return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""

    def wait(mode, starting=False):
        stop = time.monotonic() + (30 if starting else args.seconds+45)
        while children[mode].poll() is None:
            if starting and "Network drive ready" in log(mode):
                return
            if time.monotonic() > stop:
                raise RuntimeError(f"{mode} timed out")
            if link:
                link.poll()
            else:
                time.sleep(.05)
        lines = log(mode).splitlines()
        result = [line for line in lines if line.startswith("NETWORK ")]
        if starting or children[mode].returncode or not result or any(
                "ERROR:" in line or "leaked at exit" in line for line in lines):
            raise RuntimeError(f"{mode} failed\n"+"\n".join(lines[-15:]))
        summary = json.loads(result[-1][8:])
        # Ignore the separate warmup CSV. A successful drive must also cover
        # the requested interval in its per-peer report, even without --reports.
        candidates = list((folder / mode).rglob("frames-*.csv"))
        if not candidates:
            raise RuntimeError(f"No {mode} diagnostics")
        source = max(candidates, key=lambda p: p.stat().st_mtime_ns)
        with source.open(encoding="utf-8-sig", newline="") as stream:
            totals = [row for row in csv.DictReader(stream) if row["scope"] == "total"]
        if len(totals) != 1 or not float(totals[0]["elapsed_s"]) >= args.seconds:
            raise RuntimeError(f"Incomplete {mode} diagnostics: {totals}")
        summary["reported_seconds"] = float(totals[0]["elapsed_s"])
        if args.reports:
            args.reports.mkdir(parents=True, exist_ok=True)
            # Each mode owns an isolated profile. Export only the measured CSV
            # after warmup, never logs, user settings or the private seat key.
            shutil.copyfile(source, args.reports / f"frames-{mode}.csv")
        return summary

    try:
        if not args.crew:
            start("solo")
            solo = wait("solo")
        if args.delayed:
            link = SimulatedLink()
        start("server")
        wait("server", starting=True)
        names = ("client", "client2", "client3") if args.crew else ("client",)
        for name in names:
            start(name)
        clients = {name: wait(name) for name in names}
        server = wait("server")
        report = {"seconds": args.seconds, "server": server, **clients, "rendered": not args.headless}
        if args.crew:
            report["crew"] = 4
            report["night_start"] = "22:00"
        else:
            report.update(solo=solo, p95_ratio=round(clients["client"]["p95_ms"]/solo["p95_ms"], 4))
        if link:
            report.update(delayed_peer="client", added_rtt_ms=100, datagrams=link.total, dropped=link.lost)
        return report
    finally:
        if link:
            link.socket.close()
        for child in children.values():
            if child.poll() is None:
                child.kill()
                child.wait()


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--godot", type=Path, help="Godot console executable")
    source.add_argument("--game", type=Path, help="Roadward.exe from a closed test package")
    parser.add_argument("--seconds", type=int, default=40, help="5–300 seconds, up to 1200 with --crew")
    parser.add_argument("--crew", action="store_true", help="Night rain with a host and three clients. --delayed affects the first client only.")
    parser.add_argument("--headless", action="store_true")
    parser.add_argument("--offscreen", action="store_true")
    parser.add_argument("--delayed", action="store_true", help="Simulate 100 ms RTT and 5%% packet loss")
    parser.add_argument("--output", type=Path, help="Optional summary JSON")
    parser.add_argument("--reports", type=Path, help="Also retain measured frame CSVs here")
    options = parser.parse_args()
    limit = 1200 if options.crew else 300
    if not 5 <= options.seconds <= limit:
        parser.error(f"--seconds must be in [5, {limit}]")
    with tempfile.TemporaryDirectory(prefix="roadward-enet-") as temp:
        summary = json.dumps(run(options, Path(temp)), ensure_ascii=False, indent=2)
    if options.output:
        options.output.write_text(summary+"\n", encoding="utf-8")
    print(summary)
