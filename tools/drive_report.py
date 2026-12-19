"""Summarize one Roadward --trace lap into 125 m bins and a frame-time chart."""
import argparse
import csv
import math
from collections import defaultdict
from pathlib import Path


def summarize(trace: Path):
    bins = defaultdict(list)
    with trace.open(encoding="utf-8-sig") as source:
        for record in csv.DictReader(source):
            distance = float(record["metres"])
            bins[math.floor(distance / 125) * 125].append(
                (float(record["frame_ms"]), distance, int(record["streaming"]))
            )
    if not bins:
        raise ValueError("No measured frames")
    for start, frames in sorted(bins.items()):
        frames.sort()
        levels = [frames[math.ceil(len(frames) * p) - 1][0] for p in (0.50, 0.95, 0.99)]
        peak, at, _ = frames[-1]
        stream = max((ms for ms, _, active in frames if active), default=None)
        yield start, len(frames), *levels, peak, at, stream


def chart(rows):
    top = max(60, math.ceil(max(row[5] for row in rows) / 10) * 10)
    step = 960 / len(rows)

    def y(ms):
        return 352 - 284 * ms / top

    lines = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="418" viewBox="0 0 1080 418">',
        '<title>Время кадра на участках по 125 м</title>',
        '<rect width="100%" height="100%" fill="#fafaf6"/>',
        '<g font-family="sans-serif" font-size="15" fill="#243330">',
        '<text x="27" y="33" font-weight="bold">Время кадра, мс</text>',
    ]
    for x, name, color in [(272, "Максимум", "#95a6b0"), (470, "Максимум при стриминге", "#c74c26"),
                           (780, "p99", "#5a43a2"), (912, "p95", "#00776e")]:
        lines.append(f'<circle cx="{x}" cy="28" r="5" fill="{color}"/><text x="{x + 14}" y="33">{name}</text>')
    for ms in (0, 10, 22, 33, 50, top):
        pos = y(ms)
        lines.append(f'<path d="M66 {pos:.1f}h960" stroke="#c3caca" stroke-dasharray="5 3"/>')
        lines.append(f'<text x="54" y="{pos + 5:.1f}" text-anchor="end">{ms}</text>')
    for i, (start, _, _, _, _, peak, at, stream) in enumerate(rows):
        x = 66 + (i + .5) * step
        lines.append(f'<path d="M{x:.1f} 352V{y(peak):.1f}" stroke="#95a6b0" stroke-width="{min(step*.6, 12):.1f}">'
                     f'<title>{at:g} м · {peak:g} мс</title></path>')
        if stream is not None:
            lines.append(f'<circle cx="{x:.1f}" cy="{y(stream):.1f}" r="4" fill="#c74c26">'
                         f'<title>Стриминг · {stream:g} мс</title></circle>')
        if i % max(1, math.ceil(len(rows)/12)) == 0:
            lines.append(f'<text x="{x-step*.5:.1f}" y="378" text-anchor="middle">{start}</text>')
    for column, color in [(4, "#5a43a2"), (3, "#00776e")]:
        points = " ".join(f"{66 + (i+.5)*step:.1f},{y(row[column]):.1f}" for i, row in enumerate(rows))
        lines.append(f'<polyline points="{points}" stroke="{color}" stroke-width="2.5" fill="none"/>')
    lines.extend(['<text x="546" y="405" text-anchor="middle">Расстояние от старта, м</text>', '</g></svg>'])
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    parser.add_argument("--out", type=Path, default=Path("drive_06"))
    args = parser.parse_args()
    if args.out.with_suffix(".csv").resolve() == args.trace.resolve():
        parser.error("Choose an output name different from the source trace")
    rows = list(summarize(args.trace))
    with args.out.with_suffix(".csv").open("w", newline="", encoding="utf-8") as summary:
        writer = csv.writer(summary, lineterminator="\n")
        writer.writerow(["start_m", "n", "p50_ms", "p95_ms", "p99_ms", "max_ms", "max_at_m", "max_stream_ms"])
        writer.writerows(rows)
    args.out.with_suffix(".svg").write_text(chart(rows), encoding="utf-8")


if __name__ == "__main__":
    main()
