"""Exercise the actual Windows launcher without touching the player's profile."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import zipfile

from build_launcher import digest
from verify_windows import CONTENTS


ROOT = Path(__file__).resolve().parents[1]


def verify(launcher: Path, archive: Path) -> None:
    match = re.fullmatch(r"Roadward-v(\d+\.\d+\.\d+)-Play\.exe", launcher.name)
    if not match or archive.name != f"Roadward-v{match[1]}-Windows-x64.zip":
        raise ValueError("Launcher and ZIP versions differ")
    with zipfile.ZipFile(archive) as package:
        expected = {}
        for name in sorted(CONTENTS):
            with package.open(name) as stream:
                expected[name] = digest(stream)

    with tempfile.TemporaryDirectory(prefix="roadward-play-") as directory:
        base = Path(directory)
        download = base / "Загрузки с пробелами"
        download.mkdir()
        exe = download / "Дальняя дорога.exe"
        shutil.copyfile(launcher, exe)
        local = base / "Local"
        game = local / "Roadward" / match[1]
        profile = base / "Roaming"
        saves = profile / "Godot/app_userdata/Дальняя дорога"
        saves.mkdir(parents=True)
        slot = saves / "roadward_journey.json"
        backup = (ROOT / "tests/fixtures/prival_v060_stamped.json").read_bytes()
        slot.write_bytes(backup)

        def start(label, roaming=profile):
            roaming.mkdir(exist_ok=True)
            log = base / f"Лог {label}.txt"
            env = dict(os.environ, APPDATA=str(roaming), LOCALAPPDATA=str(local))
            process = subprocess.Popen(
                [str(exe), "--headless", "--quit-after", "12", "--log-file", str(log)],
                cwd=download, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
            )
            return process, log

        def finish(process, log):
            try:
                _, errors = process.communicate(timeout=90)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
                raise
            text = log.read_text(encoding="utf-8-sig", errors="replace") if log.exists() else ""
            if process.returncode or "Godot Engine" not in text or "ERROR:" in text or "leaked at exit" in text:
                raise RuntimeError(f"{log.stem}: launcher failed ({process.returncode}): {errors[:300]!r}")

        def check_files():
            if list(download.iterdir()) != [exe] or slot.read_bytes() != backup:
                raise RuntimeError("The launch changed Downloads or the saved journey")
            for name, fingerprint in expected.items():
                with (game / name).open("rb") as stream:
                    if digest(stream) != fingerprint:
                        raise RuntimeError(f"Different content for {name}")
            if list(game.rglob("*.partial")):
                raise RuntimeError("Extraction left unfinished files")
            return {name: (game / name).stat().st_mtime_ns for name in expected}

        before = time.monotonic()
        finish(*start("первый"))
        cold = time.monotonic() - before
        times = check_files()
        before = time.monotonic()
        finish(*start("повтор"))
        warm = time.monotonic() - before
        if check_files() != times:
            raise RuntimeError("Intact files were rewritten on the second launch")

        # Simulate one interruption, a missing Steam DLL and a same-size edit
        # in this disposable installation. Start twice against the same cache.
        dll = game / "steam_api64.dll"
        dll.rename(game / "steam_api64.dll.partial")
        (game / "steam_appid.txt").write_bytes(b"x" * (game / "steam_appid.txt").stat().st_size)
        first = start("восстановление")
        second = start("вторая копия", base / "OtherRoaming")
        finish(*first)
        finish(*second)
        after = check_files()
        changed = {name for name in after if after[name] != times[name]}
        if changed != {"steam_api64.dll", "steam_appid.txt"}:
            raise RuntimeError(f"Unexpected repaired files: {changed}")
        print(f"PASS {len(expected)} assets, first start {cold:.2f}s, repeat {warm:.2f}s, "
              "isolated saves and downloads, concurrent repair")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--launcher", type=Path, required=True)
    parser.add_argument("--archive", type=Path, required=True)
    args = parser.parse_args()
    verify(args.launcher.resolve(strict=True), args.archive.resolve(strict=True))
