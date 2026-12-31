"""Verify a tagged Windows Steam test ZIP in clean profiles and write its checksum."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
CONTENTS = {
    "Roadward.exe", "libgodotsteam.windows.template_release.x86_64.dll", "steam_api64.dll", "steam_appid.txt",
    "README.txt", "Benchmark.ps1", "Playtest.ps1", "CompareNetwork.ps1",
    "tools/playtest_report.py", "tools/playtest_report.html", "docs/playtest_07_ru.md",
    "docs/network_07_ru.md", "docs/voice_07_ru.md", "docs/multiplayer_ru.md",
    "licenses/Godot.txt", "licenses/Caveat-OFL.txt", "licenses/GodotSteam.md",
}


def run(executable: Path, folder: Path, profile: Path, *args: str) -> str:
    profile.mkdir()
    env = dict(os.environ, APPDATA=str(profile), LOCALAPPDATA=str(profile))
    log = profile / "godot.log"
    process = subprocess.run(
        [str(executable), "--headless", "--log-file", str(log), *args],
        cwd=folder, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=100,
    )
    output = process.stdout.decode("utf-8", errors="replace")
    text = log.read_text(encoding="utf-8-sig", errors="replace") if log.exists() else ""
    errors = [line for line in (text + "\n" + output).splitlines()
              if "ERROR:" in line or "leaked at exit" in line]
    if process.returncode or not text or errors:
        raise RuntimeError(f"{executable.name} exited with {process.returncode}, "
                           f"log present={bool(text)}, errors={errors[:10]}")
    return text


def verify(editor: Path, archive: Path, tag: str) -> None:
    if not tag.startswith("v") or archive.name != f"Roadward-{tag}-Windows-x64.zip":
        raise ValueError(f"Archive name does not match tag {tag}")
    with tempfile.TemporaryDirectory(prefix="roadward-release-") as temp:
        base = Path(temp)
        game = base / "game"
        with zipfile.ZipFile(archive) as package:
            names = package.namelist()
            if len(names) != len(CONTENTS) or set(names) != CONTENTS:
                raise ValueError(f"Duplicate or unexpected ZIP entries: {set(names) ^ CONTENTS}")
            if any(not entry.file_size for entry in package.infolist()):
                raise ValueError("Empty file in release ZIP")
            package.extractall(game)  # Reads every entry and verifies its CRC.
        if (game / "steam_appid.txt").read_text(encoding="ascii").strip() != "480":
            raise ValueError("Windows test ZIP is missing AppID 480")
        for dll in ("libgodotsteam.windows.template_release.x86_64.dll", "steam_api64.dll"):
            if (game / dll).read_bytes() != (ROOT / "native/steam" / dll).read_bytes():
                raise ValueError(f"Steam binary differs from the tagged source: {dll}")
        exe = game / "Roadward.exe"
        run(exe, game, base / "startup", "--quit-after", "60")

        # Godot's editor needs the debug extension, not the release DLL used by the game.
        # Keep the check outside the project so resources must come from the embedded PCK.
        check = base / "check"
        steam = check / "native/steam"
        steam.mkdir(parents=True)
        shutil.copy2(ROOT / "native/steam/libgodotsteam.windows.template_debug.x86_64.dll", steam)
        shutil.copy2(game / "steam_api64.dll", steam)
        script = shutil.copy2(ROOT / "tools/check_pack.gd", check)
        result = run(editor, check, base / "campaign", "--main-pack", str(exe), "--script", str(script),
                     "--", "--steam-test")
        expected = f"PASS packed resources and campaign {tag[1:]}"
        if expected not in result.splitlines():
            raise ValueError(f"Missing successful pack check for {tag}")
        print(expected)
    with archive.open("rb") as stream:
        digest = hashlib.sha256()
        for data in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(data)
    checksum = f"{digest.hexdigest()}  {archive.name}"
    archive.with_suffix(".zip.sha256").write_text(checksum + "\n", encoding="ascii", newline="\n")
    print(checksum)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    args = parser.parse_args()
    verify(args.godot.resolve(strict=True), args.archive.resolve(strict=True), args.tag)
