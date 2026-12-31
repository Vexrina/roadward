"""Wrap the verified Windows release ZIP in a one-click, per-user game launcher."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

from verify_windows import CONTENTS


SOURCE = Path(__file__).resolve().parent / "launcher"


def digest(stream):
    sha = hashlib.sha256()
    for data in iter(lambda: stream.read(1024 * 1024), b""):
        sha.update(data)
    return sha.hexdigest()


def manifest(archive: Path, version: str) -> str:
    with archive.open("rb") as stream:
        checksum = digest(stream)
    expected = archive.with_suffix(".zip.sha256").read_text(encoding="ascii").strip()
    if expected != f"{checksum}  {archive.name}":
        raise ValueError("The ZIP differs from its verified checksum")
    assets = []
    with zipfile.ZipFile(archive) as package:
        if len(package.namelist()) != len(CONTENTS) or set(package.namelist()) != CONTENTS:
            raise ValueError("Unexpected or duplicate entry in the game ZIP")
        # Generate destinations from the release allowlist, not from arbitrary ZIP names.
        for name in sorted(CONTENTS):
            with package.open(name) as stream:
                hash_value = digest(stream)
            size = package.getinfo(name).file_size
            assets.append(f'new Asset("{name}", {size}L, "{hash_value}"),')
    return f'''using System.Reflection;
[assembly: AssemblyTitle("Дальняя дорога")]
[assembly: AssemblyProduct("Roadward")]
[assembly: AssemblyVersion("{version}.0")]
[assembly: AssemblyFileVersion("{version}.0")]
namespace Roadward {{
    internal static partial class Launcher {{
        internal const string VersionNumber = "{version}";
        private const string ZipDigest = "{checksum}";
        private static readonly Asset[] Assets = {{
            {" ".join(assets)}
        }};
    }}
}}
'''


def build(archive: Path, output: Path) -> Path:
    match = re.fullmatch(r"Roadward-v(\d+\.\d+\.\d+)-Windows-x64\.zip", archive.name)
    if not match:
        raise ValueError("Expected a versioned Windows release ZIP")
    version = match.group(1)
    source = manifest(archive, version)
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    common = [str(compiler), "/nologo", "/optimize+", "/platform:x64", "/codepage:65001",
              "/r:System.Drawing.dll"]
    badge = str(SOURCE / "Badge.cs")
    output.mkdir(parents=True, exist_ok=True)
    filename = f"Roadward-v{version}-Play.exe"
    with tempfile.TemporaryDirectory(prefix="roadward-launcher-") as directory:
        tmp = Path(directory)
        (tmp / "Release.cs").write_text(source, encoding="utf-8-sig")
        subprocess.run([*common, "/out:icon.exe", "/define:BUILD_ICON", badge], cwd=tmp, check=True)
        subprocess.run([str(tmp / "icon.exe"), "Roadward.ico"], cwd=tmp, check=True)
        subprocess.run([*common, "/target:winexe", "/win32icon:Roadward.ico",
                        "/r:System.IO.Compression.dll", "/r:System.Windows.Forms.dll",
                        f"/resource:{archive},Roadward.zip", f"/out:{filename}",
                        badge, str(SOURCE / "Launcher.cs"), "Release.cs"], cwd=tmp, check=True)
        target = output / filename
        shutil.copyfile(tmp / filename, target)
    with target.open("rb") as stream:
        line = f"{digest(stream)}  {filename}"
    target.with_suffix(".exe.sha256").write_text(line + "\n", encoding="ascii", newline="\n")
    print(line)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", required=True, type=Path, help="ZIP with its adjacent .zip.sha256")
    parser.add_argument("--output-dir", type=Path, help="Defaults to the ZIP directory")
    args = parser.parse_args()
    build(args.archive.resolve(strict=True), args.output_dir or args.archive.parent)
