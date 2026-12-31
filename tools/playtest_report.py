"""Сводка локальных журналов Roadward --playtest. Требуется Python 3.10+."""
import argparse
import csv
import io
import math
import statistics
import zlib
from collections import Counter
from dataclasses import dataclass
from html import escape
from pathlib import Path
from string import Template

HEADER = "elapsed_seconds,event,stop_type,detail,task_no,distance_m,duration_seconds".split(",")
REVIEW = ["session_id", "voluntary_after_departure_s", "scenic_stops"]
KINDS = {"parcel": "Посылка", "ride": "Попутчик", "find": "Поиск", "parts": "Запчасть",
         "photo": "Фотография", "tow": "Буксировка"}
SITES = {"station": "станция", "camp": "лагерь", "rest": "съезд", "lookout": "метеопост",
         "lodge": "дом дорожника", "event": "событие"}
LABELS = {
    "start": "Начало", "finish": "Завершение", "exit_request": "Запрос выхода",
    "exit": "Выход из машины", "depart": "Выезд", "stop": "Остановка", "view": "Смотровая",
    "sit": "У костра", "talk": "Разговор без покупки", "photo": "Снимок", "wash_try": "Начало мойки",
    "wash": "Мойка", "cook": "Проба готовки", "craft": "Проба крафта", "use": "Выбор E/Y",
    "field": "Меню TAB/X", "task_start": "Поручение принято", "task_resume": "Восстановлено из сохранения",
    "task_done": "Выполнено", "task_cancel": "Отмена", "task_open": "Не завершено", "task_leg": "Новый этап",
}
DETAILS = {"solo": "Один игрок", "host": "Водитель", "client": "Пассажир", "prival": "из Привала",
           "road": "в дороге", "brake": "с торможением", "parked": "на месте", "story": "по сюжету",
           "task": "по поручению", "rider": "пассажир", "forced": "двигатель или топливо",
           "candidate": "проверить по видео", **KINDS}
TARGETS = {"short": (120, 300), "medium": (600, 900)}


@dataclass(frozen=True)
class Event:
    at: float
    title: str
    site: str
    detail: str
    number: int | None
    distance: int | None
    duration: float | None


def number(text: str, whole=False):
    value = int(text) if whole else float(text)
    if not 0 <= value <= 1_000_000_000 or not math.isfinite(value):
        raise ValueError("Ожидалось конечное неотрицательное число")
    return value


def read_events(data: bytes):
    reader = csv.reader(io.StringIO(data.decode("utf-8-sig")), strict=True)
    header = next(reader, [])
    if header not in (HEADER, HEADER[:3]):
        raise ValueError("Неизвестный формат журнала")
    events = []
    for row in reader:
        if not row:
            continue
        try:
            if len(row) != len(header):
                raise ValueError
            at, title, site, detail, no, meters, duration = row + [""] * (len(HEADER) - len(row))
            event = Event(number(at), title, site if site in SITES else "", detail if detail in DETAILS else "",
                          number(no, True) if no else None, number(meters, True) if meters else None,
                          number(duration) if duration else None)
            if (title not in LABELS or (title == "start") != (not events)
                    or events and (events[-1].title == "finish" or event.at < events[-1].at)
                    or title.startswith("task_") and (not event.number or not event.distance)):
                raise ValueError
        except ValueError as exc:
            raise ValueError(f"Проверьте событие в строке {reader.line_num}") from exc
        events.append(event)
    if not events:
        raise ValueError("Пустой журнал")
    return events


def assignments(events):
    active = None
    legs = 1
    for item in events:
        if item.title in ("task_start", "task_resume"):
            active, legs = item, 1
        elif item.title == "task_leg":
            legs += 1
        elif item.title in ("task_done", "task_cancel", "task_open"):
            if not active or active.number != item.number:
                raise ValueError("Нарушена последовательность поручений")
            yield task_row(active, legs, item.title, item.duration)
            active = None
    if active:
        yield task_row(active, legs, "task_open", None)


def task_row(start, legs, status, duration):
    if start.title == "task_resume":
        duration = None
    no = start.number
    band = "short" if no <= 3 else "medium" if no <= 10 else "long"
    hit = None
    if status == "task_done" and duration is not None and band in TARGETS:
        low, high = TARGETS[band]
        hit = int(low <= duration <= high)
    return dict(task_no=no, kind=start.detail, distance_m=start.distance, legs=legs, band=band,
                status=status, elapsed_s=duration, within_target=hit, resumed=int(start.title == "task_resume"))


def summarize(events):
    counts = Counter(e.title for e in events)
    first = {}
    marker_stops = set()
    possible = None
    stop = None
    for e in events:
        first.setdefault(e.title, e)
        if e.title == "stop":
            stop = e if e.detail == "candidate" else None
            if stop and possible is None and "depart" in first:
                possible = round(max(0, e.at - (e.duration or 0) - first["depart"].at), 2)
        if stop and e.title in ("view", "wash", "photo") and e.detail != "task":
            marker_stops.add(stop.at)
    total = counts["use"] + counts["field"]
    stats = dict(role=events[0].detail, length_s=events[-1].at, complete=int("finish" in first))
    for name in ("exit_request", "exit", "depart", "use", "field"):
        stats[f"first_{name}_s"] = first[name].at if name in first else None
    stats.update(exit_wait_s=first["exit"].duration if "exit" in first else None,
                 departure=first["depart"].detail if "depart" in first else "",
                 candidate_after_departure_s=possible, scenic_candidates=len(marker_stops) if "depart" in first else None,
                 use_percent=round(100 * counts["use"] / total, 1) if total else None)
    for key in ("use", "field", "view", "photo", "wash_try", "wash", "sit", "talk", "craft", "cook"):
        stats[key] = counts[key]
    return stats


def table_file(path, names, records):
    with path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=names, lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)


def reviews(path, sessions):
    """Keep observer entries across runs. Never recreate an existing form."""
    answered = {}
    if path.exists():
        with path.open(encoding="utf-8-sig", newline="") as stream:
            reader = csv.reader(stream, strict=True)
            if next(reader, []) != REVIEW:
                raise ValueError("Неверный заголовок review.csv")
            for row in reader:
                if not row:
                    continue
                if len(row) != 3 or row[0] in answered:
                    raise ValueError(f"Проверьте строку {reader.line_num} в review.csv")
                key, when, how_many = row
                answered[key] = (number(when) if when not in ("", "-") else when,
                                 number(how_many, True) if how_many else None)
    missing = []
    for session in sessions:
        key = session["session_id"]
        when, count = answered.get(key, ("", None))
        if isinstance(when, float) and when > session["length_s"] and session["complete"]:
            raise ValueError(f"Остановка позже конца поездки {key}")
        session[REVIEW[1]], session[REVIEW[2]] = when, count
        if key not in answered:
            missing.append({REVIEW[0]: key})
    if not path.exists():
        table_file(path, REVIEW, missing)
    elif missing:
        with path.open("a", encoding="utf-8", newline="") as stream:
            if not path.read_bytes().endswith((b"\n", b"\r")):
                stream.write("\n")
            csv.DictWriter(stream, fieldnames=REVIEW, lineterminator="\n").writerows(missing)


def clock(value):
    if value == "-":
        return "Не было"
    if value in ("", None):
        return "—"
    mins, secs = divmod(round(value), 60)
    return f"{mins:02d}:{secs:02d}"


def cells(*values):
    return "<tr>" + "".join(f"<td>{escape(str(v))}</td>" for v in values) + "</tr>"


def session_row(s):
    percent = s["use_percent"]
    ratio = "—" if percent is None else f'{percent:g} %'.replace(".", ",")
    attempts = f'{s["craft"]} / {s["cook"]}'
    timing = f'{s["exit_wait_s"]:g} с'.replace(".", ",") if s["exit_wait_s"] is not None else "—"
    return cells(s["session_id"], DETAILS.get(s["role"], "Архив"),
                 ("" if s["complete"] else "≥ ") + clock(s["length_s"]),
                 clock(s["first_exit_s"]), timing, clock(s["first_depart_s"]),
                 clock(s["candidate_after_departure_s"]), clock(s[REVIEW[1]]),
                 f'{s["use"]} / {s["field"]}', ratio,
                 s["scenic_candidates"] if s["scenic_candidates"] is not None else "—",
                 s[REVIEW[2]] if s[REVIEW[2]] is not None else "—", attempts)


def assignment_row(task):
    status = LABELS[task["status"]]
    if task["resumed"]:
        status += " · из сохранения"
    band = {"short": "2–5 мин", "medium": "10–15 мин", "long": "Длинное"}[task["band"]]
    outcome = {1: "В пределах", 0: "Вне цели", None: "—"}[task["within_target"]]
    return cells(task["session_id"], task["task_no"], KINDS.get(task["kind"], "—"), task["legs"],
                 f'{task["distance_m"] / 1000:.1f} км'.replace(".", ","), clock(task["distance_m"] / 15),
                 clock(task["elapsed_s"]), band, outcome, status)


def timeline(s, events):
    items = []
    seen = set()
    for e in events:
        if e.title in ("use", "field") and e.title in seen:
            continue
        seen.add(e.title)
        label = " · ".join(filter(None, (LABELS[e.title], DETAILS.get(e.detail), SITES.get(e.site))))
        at = e.at - (e.duration or 0) if e.title == "stop" else e.at
        items.append((at, f'<li><time>{clock(at)}</time>{escape(label)}</li>'))
    info = " · ".join(f"{LABELS[key]} {s[key]}" for key in ("view", "photo", "wash", "sit", "talk"))
    return (f'<details><summary>{s["session_id"]} &nbsp; {info}</summary><ol>'
            + "".join(item[1] for item in sorted(items, key=lambda x: x[0])) + "</ol></details>")


def report(sessions, tasks, timelines):
    known = [s[REVIEW[1]] for s in sessions if isinstance(s[REVIEW[1]], float)]
    measured = [t for t in tasks if t["status"] == "task_done" and t["elapsed_s"] is not None]
    outcome = {}
    for band in TARGETS:
        hits = [t["within_target"] for t in measured if t["band"] == band]
        outcome[band] = f"{sum(hits)} из {len(hits)}" if hits else "нет замеров"
    template = Template(Path(__file__).with_suffix(".html").read_text(encoding="utf-8"))
    return template.substitute(
        count=len(sessions),
        full=sum(bool(s["complete"] and 2700 <= s["length_s"] <= 3600) for s in sessions),
        median=clock(statistics.median(known) if known else None), measured=len(measured),
        known=f"медиана · {len(known)}" if known else "нет отметок", **outcome,
        sessions="".join(map(session_row, sessions)), timelines="".join(timelines),
        tasks="".join(map(assignment_row, tasks)) or '<tr><td colspan="10">Поручений в этих журналах нет.</td></tr>',
    )


def build(inputs, out):
    paths = []
    for source in inputs:
        paths.extend(sorted(source.glob("playtest-*.csv")) if source.is_dir() else [source])
    if not paths:
        raise ValueError("Не найдено журналов playtest-*.csv")
    outputs = [out / name for name in ("report.html", "sessions.csv", "tasks.csv", "review.csv")]
    if set(map(Path.resolve, outputs)) & set(map(Path.resolve, paths)):
        raise ValueError("Выберите отдельную папку для отчёта")
    sessions, tasks, timelines = [], [], []
    keys = set()
    for path in dict.fromkeys(map(Path.resolve, paths)):
        raw = path.read_bytes()
        # Stable anonymous reference for the local review sheet. No file
        # names or absolute paths are embedded in any generated report.
        key = f"S{zlib.crc32(path.name.encode() + raw):08X}"
        if key in keys:
            raise ValueError("Обнаружены повторяющиеся журналы")
        keys.add(key)
        try:
            events = read_events(raw)
            row = dict(session_id=key, **summarize(events))
            sessions.append(row)
            tasks.extend(dict(session_id=key, **task) for task in assignments(events))
            timelines.append(timeline(row, events))
        except (ValueError, csv.Error) as exc:
            raise ValueError(f"Журнал {len(keys)}. {exc}") from exc
    out.mkdir(parents=True, exist_ok=True)
    reviews(outputs[3], sessions)
    table_file(outputs[1], sessions[0].keys(), sessions)
    table_file(outputs[2], ["session_id", "task_no", "kind", "distance_m", "legs", "band",
                            "status", "elapsed_s", "within_target", "resumed"], tasks)
    outputs[0].write_text(report(sessions, tasks, timelines), encoding="utf-8")
    return outputs[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+", help="CSV или папки с журналами playtest-*.csv")
    parser.add_argument("--out", type=Path, default=Path("playtest-report"), help="Папка результатов")
    args = parser.parse_args()
    try:
        print(build(args.inputs, args.out))
    except (OSError, ValueError, csv.Error) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
