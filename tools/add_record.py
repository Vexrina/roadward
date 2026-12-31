"""Add a disc or tape from 3–5 local source recordings. Requires FFmpeg."""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
MUSIC = ROOT / "assets/music"
SOURCES = ROOT / "sound/music"
CATALOG = ROOT / "scripts/station/loot_catalog.gd"


def quoted(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def encode(ffmpeg: str, source: Path, dest: Path) -> None:
    base = [ffmpeg, "-nostdin", "-hide_banner", "-nostats", "-i", str(source),
            "-map", "0:a:0", "-vn", "-ac", "2", "-ar", "48000"]
    meter = subprocess.run(base + ["-af", "loudnorm=I=-15.5:TP=-1.5:print_format=json",
                                   "-f", "null", "-"], stderr=subprocess.PIPE, check=True)
    stats = meter.stderr.decode("utf-8", errors="replace")
    measurements = json.loads(stats[stats.rindex("{"):stats.rindex("}")+1])
    # Apply one constant gain. Retain the original dynamics and leave peak headroom.
    integrated, peak = (float(measurements[key]) for key in ("input_i", "input_tp"))
    if not math.isfinite(integrated) or not math.isfinite(peak):
        raise SystemExit(f"No measurable audio in {source.name}")
    gain = min(-15.5-integrated, -1.5-peak)
    print(f"{source.stem}  {integrated:.1f} LUFS  {gain:+.1f} dB", flush=True)
    subprocess.run(base + ["-loglevel", "error", "-af", f"volume={gain:.2f}dB",
                           "-map_metadata", "-1", "-c:a", "libvorbis", "-q:a", "5.5",
                           "-n", str(dest)], check=True)


def resource(names: list[str], titles: list[str], mood: str) -> str:
    entries = ['[gd_resource type="Resource" format=3]', '',
               '[ext_resource type="Script" path="res://scripts/audio/track_def.gd" id="1"]']
    entries += [f'[ext_resource type="AudioStream" path="res://assets/music/records/{file}" id="{i}"]'
                for i, file in enumerate(names, 2)]
    links = ", ".join(f'ExtResource("{i}")' for i in range(2, len(names)+2))
    labels = ", ".join(map(quoted, titles))
    entries += ["", "[resource]", 'script = ExtResource("1")', 'style = "Авторский сборник"',
                "mood = " + quoted(mood), f"titles = PackedStringArray({labels})",
                f"tracks = Array[AudioStream]([{links}])", ""]
    return "\n".join(entries)


def add(args: argparse.Namespace) -> None:
    sources = [path.resolve(strict=True) for path in args.tracks]
    if len(set(sources)) != len(sources) or not 3 <= len(sources) <= 5:
        raise SystemExit("Supply 3 to 5 different songs in playback order.")
    for path in sources:
        if not path.is_relative_to(SOURCES.resolve()) or path.suffix.lower() not in {".mp3", ".flac", ".wav"}:
            raise SystemExit("Keep MP3, FLAC or WAV originals under sound/music/.")
        with path.open("rb") as stream:
            if stream.read(40).startswith(b"version https://git-lfs.github.com/"):
                raise SystemExit(f"Run git lfs pull to retrieve {path.name}.")
    text = CATALOG.read_text(encoding="utf-8")
    fields = {m[1]: m[2] for m in re.finditer(r"^const (RECORDS|STARTER_RECORDS) := (\[.*?\])$",
                                                text, re.MULTILINE | re.DOTALL)}
    records = json.loads(fields["RECORDS"])
    starters = json.loads(fields["STARTER_RECORDS"])
    title = (args.title or sources[0].stem).strip()
    if not title or title in records:
        raise SystemExit("Choose a unique album title with --title.")
    if args.shelf and len(starters) >= 3:
        raise SystemExit("All three starting slots are occupied. Omit --shelf for a collectible.")
    index = len(records)
    names = [f"road_{index:02}_{i}.ogg" for i in range(len(sources))]
    album = MUSIC / f"album_{index:02}.tres"
    files = [MUSIC / "records" / name for name in names]
    if any(path.exists() for path in [album, *files]):
        raise SystemExit("The next album number is already in use. No files changed.")
    updated = text.replace(fields["RECORDS"], fields["RECORDS"][:-1] + ",\n\t" + quoted(title) + "]", 1)
    if args.shelf:
        starters.append(f"{args.shelf}@{index}")
        updated = updated.replace(fields["STARTER_RECORDS"], json.dumps(starters, ensure_ascii=False), 1)
    ffmpeg = shutil.which(args.ffmpeg)
    if not ffmpeg:
        raise SystemExit("Install FFmpeg or pass --ffmpeg PATH.")
    cache = ROOT / ".godot"
    cache.mkdir(exist_ok=True)
    (MUSIC / "records").mkdir(exist_ok=True)
    with TemporaryDirectory(dir=cache, prefix="record-") as work:
        stage = Path(work)
        for source, name in zip(sources, names):
            encode(ffmpeg, source, stage / name)
        if CATALOG.read_text(encoding="utf-8") != text:
            raise SystemExit("The catalogue changed during encoding. Run again.")
        # Publish only after every track was decoded and encoded successfully.
        (stage / album.name).write_text(resource(names, [s.stem for s in sources], args.mood),
                                         encoding="utf-8", newline="\n")
        (stage / CATALOG.name).write_text(updated, encoding="utf-8", newline="\n")
        for path in [*files, album]:
            (stage / path.name).rename(path)
        (stage / CATALOG.name).replace(CATALOG)
    print(f"Album {index} · {title}. Import the new Ogg files in Godot.")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tracks", type=Path, nargs="+")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--title", help="Album name (defaults to the first song)")
    parser.add_argument("--shelf", choices=("disc", "cassette"), help="Also include in new trips")
    parser.add_argument("--mood", default="Дорога")
    add(parser.parse_args())
