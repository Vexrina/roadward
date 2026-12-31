"""Export the GDScript game using Godot 4.7.2 and a standard Windows x64 template."""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


def check_models(root: Path) -> None:
    """Catch missing LFS payloads before copying an incomplete build."""
    for model in ("roadside/pole", "roadside/pine", "roadside/bush", "roadside/scrub", "vehicle/wagon"):
        path = root / "assets" / f"{model}.glb"
        if path.is_file():
            with path.open("rb") as stream:
                if stream.read(4) == b"glTF":
                    continue
        raise SystemExit(f'Missing GLB {path.name}. Run git lfs pull --include="assets/**"')


def check_recordings(root: Path) -> None:
    """A partial checkout must not produce an apparently valid, silent build."""
    music = root / "assets" / "music"
    missing = []
    for album in music.glob("album_*.tres"):
        sources = re.findall(r'path="res://(assets/music/records/[^"]+\.ogg)"',
                             album.read_text(encoding="utf-8-sig"))
        for source in sources:
            path = root / source
            if path.is_file():
                with path.open("rb") as stream:
                    if stream.read(4) == b"OggS":
                        continue
            missing.append(source)
    if missing:
        raise SystemExit('Missing recordings. Run git lfs pull --include="assets/**"\n'
                         + "\n".join(sorted(set(missing))))


def closed_instructions(root: Path, package: ZipFile) -> None:
    """Keep the Windows test kit self-contained, without source or spoiler links."""
    intro = (root / "tools/closed_test_ru.txt").read_text(encoding="utf-8-sig")
    package.writestr("README.txt", intro.replace("\n", "\r\n").encode("utf-8-sig"))
    for name in ("playtest_07_ru.md", "network_07_ru.md", "voice_07_ru.md", "Мультиплеер.md"):
        text = (root / "docs" / name).read_text(encoding="utf-8-sig")
        if name == "voice_07_ru.md":
            text = text.partition("## Устройство передачи")[0].rstrip() + "\n"
        text = re.sub(r"\[([^\]]+)\]\(Roadward_GDD_[^)]+\)", r"\1", text)
        text = text.replace("(../tools/Playtest.ps1)", "(../Playtest.ps1)")
        dest = "multiplayer_ru.md" if name == "Мультиплеер.md" else name
        package.writestr("docs/" + dest, text.encode("utf-8"))


def build(editor: Path, template: Path | None, app_id: int = 0,
          output_dir: Path | None = None) -> None:
    root = Path(__file__).resolve().parents[1]
    check_recordings(root)
    check_models(root)
    output = (output_dir or root / "dist") / "Roadward.exe"
    output.parent.mkdir(parents=True, exist_ok=True)
    (output.parent / ".gdignore").touch()
    cache = root / ".godot"
    cache.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="windows-export-", dir=cache) as temp:
        stage = Path(temp)
        # The C# assembly hosts editor tools. The game itself uses GDScript.
        config = (root / "project.godot").read_text(encoding="utf-8-sig")
        config = config.replace('"C#", ', "")
        config = re.sub(r"^\[(dotnet|editor_plugins)\].*?(?=^\[|\Z)", "", config,
                        flags=re.MULTILINE | re.DOTALL)
        if app_id < 0:
            raise ValueError("Invalid Steam AppID")
        config = re.sub(r"^steam/app_id=\d+$", f"steam/app_id={app_id or 480}",
                        config, flags=re.MULTILINE)
        closed_test = app_id in (0, 480)
        if closed_test:
            # The release template does not run standalone --script drivers.
            # Flush readiness messages before the loopback client is started.
            config = re.sub(r"^run/main_scene=.*$", 'run/main_scene="res://bench/launch.tscn"\n'
                            'run/flush_stdout_on_print=true', config, flags=re.MULTILINE)
        (stage / "project.godot").write_text(config, encoding="utf-8")
        for folder in ("scripts", "scenes", "assets", "data", "native"):
            if (root / folder).is_dir():
                shutil.copytree(root / folder, stage / folder)
        for name in ("icon.svg", "default_bus_layout.tres"):
            shutil.copy2(root / name, stage / name)
        preset = (root / "export_presets.cfg").read_text(encoding="utf-8")
        if closed_test:
            bench = stage / "bench"
            bench.mkdir()
            for name in ("launch.tscn", "launch.gd", "driver.gd"):
                shutil.copy2(root / "tools/bench" / name, bench / name)
            for script in ("driving_bench", "stream_bench", "camp_drive", "network_drive"):
                source = (root / "tests" / f"{script}.gd").read_text(encoding="utf-8-sig")
                source = source.replace("extends SceneTree", 'extends "res://bench/driver.gd"', 1)
                (bench / f"{script}.gd").write_text(source.replace("res://tests/", "res://bench/"), encoding="utf-8")
            preset = preset.replace("[preset.0]", '[preset.0]\ncustom_features="closed_test"')
        if template is not None:
            path = template.resolve(strict=True).as_posix()
            preset = preset.replace('custom_template/release=""', f'custom_template/release="{path}"')
        (stage / "export_presets.cfg").write_text(preset, encoding="utf-8")
        command = [str(editor.resolve(strict=True)), "--headless", "--path", str(stage)]
        license_path = stage / "Godot.txt"
        subprocess.run(command + ["--quit", "--script", str(root / "tools/export_licenses.gd"),
                                  "--", str(license_path)], check=True)
        license_text = license_path.read_text(encoding="utf-8")
        license_path.unlink()
        subprocess.run(command + ["--editor", "--import"], check=True)
        binary = stage / "Roadward.exe"
        subprocess.run(command + ["--export-release", "Windows Desktop", str(binary)], check=True)
        for dll in ("libgodotsteam.windows.template_release.x86_64.dll", "steam_api64.dll"):
            shutil.copy2(stage / dll, output.parent / dll)
        (output.parent / "steam_appid.txt").write_text(f"{app_id or 480}\n", encoding="ascii")
        shutil.move(binary, output)
    version = re.search(r'^config/version="([\w.-]+)"$', config, re.MULTILINE).group(1)
    archive = output.with_name(f"Roadward-v{version}-Windows-x64.zip")
    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as package:
        if closed_test:
            for name in ("Benchmark.ps1", "Playtest.ps1", "CompareNetwork.ps1"):
                package.write(root / "tools" / name, name)
            for name in ("playtest_report.py", "playtest_report.html"):
                package.write(root / "tools" / name, f"tools/{name}")
            closed_instructions(root, package)
        package.writestr("licenses/Godot.txt", license_text)
        package.write(root / "assets/fonts/OFL.txt", "licenses/Caveat-OFL.txt")
        package.write(root / "native/steam/license.md", "licenses/GodotSteam.md")
        for name in ("Roadward.exe", "libgodotsteam.windows.template_release.x86_64.dll",
                     "steam_api64.dll", "steam_appid.txt"):
            package.write(output.parent / name, name)
    print(archive)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True, help="Godot editor console executable")
    parser.add_argument("--template", type=Path, help="Optional windows_release_x86_64.exe template")
    parser.add_argument("--output-dir", type=Path, help="Destination for the build and archive (default dist/)")
    parser.add_argument("--steam-app-id", type=int, default=0, help="Steam AppID. Omit for a closed test with 480.")
    args = parser.parse_args()
    build(args.godot, args.template, args.steam_app_id, args.output_dir)
