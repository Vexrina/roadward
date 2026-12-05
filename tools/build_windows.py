"""Export the GDScript game using Godot 4.7.2 and a standard Windows x64 template."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


def build(editor: Path, template: Path | None) -> None:
    root = Path(__file__).resolve().parents[1]
    output = root / "dist" / "Roadward.exe"
    output.parent.mkdir(exist_ok=True)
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
        (stage / "project.godot").write_text(config, encoding="utf-8")
        for folder in ("scripts", "scenes", "assets", "native"):
            if (root / folder).is_dir():
                shutil.copytree(root / folder, stage / folder)
        shutil.copy2(root / "icon.svg", stage / "icon.svg")
        preset = (root / "export_presets.cfg").read_text(encoding="utf-8")
        if template is not None:
            path = template.resolve(strict=True).as_posix()
            preset = preset.replace('custom_template/release=""', f'custom_template/release="{path}"')
        (stage / "export_presets.cfg").write_text(preset, encoding="utf-8")
        command = [str(editor.resolve(strict=True)), "--headless", "--path", str(stage)]
        subprocess.run(command + ["--editor", "--import"], check=True)
        binary = stage / "Roadward.exe"
        subprocess.run(command + ["--export-release", "Windows Desktop", str(binary)], check=True)
        for dll in ("libgodotsteam.windows.template_release.x86_64.dll", "steam_api64.dll"):
            shutil.copy2(stage / dll, output.parent / dll)
        (output.parent / "steam_appid.txt").write_text("480\n", encoding="ascii")
        binary.replace(output)
    version = re.search(r'^config/version="([\w.-]+)"$', config, re.MULTILINE).group(1)
    archive = output.with_name(f"Roadward-v{version}-Windows-x64.zip")
    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as package:
        for name in ("Roadward.exe", "libgodotsteam.windows.template_release.x86_64.dll",
                     "steam_api64.dll", "steam_appid.txt"):
            package.write(output.parent / name, name)
    print(archive)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True, help="Godot editor console executable")
    parser.add_argument("--template", type=Path, help="Optional windows_release_x86_64.exe template")
    args = parser.parse_args()
    build(args.godot, args.template)
