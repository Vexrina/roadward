"""Synthetic, anonymous playtest fixtures. No player profiles are accessed."""
import csv
import tempfile
import unittest
from pathlib import Path

if __package__:
    from . import playtest_report as report
else:
    import playtest_report as report


def event(at, title, site="", detail="", number="", distance="", duration=""):
    return ",".join(map(str, (at, title, site, detail, number, distance, duration)))


def example(index=0):
    rows = [
        event(0, "start", "", "solo"), event(10, "use"), event(11, "exit_request", "", "brake"),
        event(13, "exit", "", "brake", duration=2), event(80, "field"), event(90, "use"),
        event(160, "depart", "", "prival"), event(240, "stop", "station", "story", duration=3),
        event(320, "stop", "", "forced", duration=3), event(400, "stop", "rest", "task", duration=3),
        event(460+index, "stop", "station", "candidate", duration=3),
        event(490, "view", "station"), event(499, "wash_try"), event(510, "wash"),
        event(550, "photo"), event(560, "sit"), event(570, "talk"), event(580, "craft"), event(590, "cook"),
        event(600, "task_start", "station", "parcel", 1, 2000),
        event(720, "task_done", "camp", "parcel", 1, 2000, 120),
        event(730, "task_start", "", "find", 4, 11500),
        event(1670, "task_done", "station", "find", 4, 11500, 940),
        event(1690, "task_start", "", "photo", 11, 14000),
        event(1740, "task_leg", "rest", "photo", 11, 14000, 50),
        event(2500, "task_done", "station", "photo", 11, 14000, 810),
        event(2590, "task_start", "", "tow", 12, 15000),
        event(2600, "task_cancel", "", "tow", 12, 15000, 10), event(3000+index, "finish"),
    ]
    return "\n".join([",".join(report.HEADER), *rows]) + "\n"


class ReportTest(unittest.TestCase):
    def setUp(self):
        area = tempfile.TemporaryDirectory()
        self.addCleanup(area.cleanup)
        self.base = Path(area.name)
        self.out = self.base / "out"

    def rows(self, file):
        with (self.out / file).open(encoding="utf-8-sig", newline="") as src:
            return list(csv.DictReader(src))

    def test_summary(self):
        rows = report.read_events(example().encode())
        summary = report.summarize(rows)
        self.assertEqual(summary["use_percent"], 66.7)
        self.assertEqual(summary["first_exit_s"], 13)
        self.assertEqual(summary["exit_wait_s"], 2)
        self.assertEqual(summary["candidate_after_departure_s"], 297)
        self.assertEqual(summary["scenic_candidates"], 1)
        for key in ["view", "photo", "wash", "sit", "talk", "craft", "cook"]:
            self.assertEqual(summary[key], 1)
        tasks = list(report.assignments(rows))
        self.assertEqual([task["within_target"] for task in tasks], [1, 0, None, None])
        self.assertEqual(tasks[2]["legs"], 2)
        self.assertEqual(tasks[2]["elapsed_s"], 810)
        self.assertEqual(tasks[3]["status"], "task_cancel")

    def test_missing_information(self):
        events = report.read_events(b"elapsed_seconds,event,stop_type\n0,start,\n41,exit,camp\n")
        summary = report.summarize(events)
        self.assertEqual(summary["complete"], 0)
        for key in ("first_depart_s", "candidate_after_departure_s", "scenic_candidates", "use_percent"):
            self.assertIsNone(summary[key])
        events += [report.Event(42, "task_resume", "", "ride", 7, 9000, None),
                   report.Event(190, "task_done", "camp", "ride", 7, 9000, 148),
                   report.Event(195, "task_start", "camp", "tow", 8, 12000, None)]
        tasks = list(report.assignments(events))
        self.assertIsNone(tasks[0]["elapsed_s"])
        self.assertEqual(tasks[1]["status"], "task_open")

    def test_local_report_and_review(self):
        inputs = []
        for i in range(5):
            name = self.base / f"playtest-PrivateName-{i}.csv"
            name.write_text(example(i), encoding="utf-8-sig")
            inputs.append(name)
        html = report.build([self.base], self.out)
        self.assertEqual(len(self.rows("sessions.csv")), 5)
        self.assertEqual(len(self.rows("tasks.csv")), 20)
        review = self.rows("review.csv")
        self.assertTrue(all(not row[report.REVIEW[1]] for row in review))
        review[0].update(voluntary_after_departure_s=299, scenic_stops=0)
        review[1].update(voluntary_after_departure_s="-", scenic_stops=1)
        path = self.out / "review.csv"
        report.table_file(path, report.REVIEW, review)
        original = path.read_bytes()
        report.build(inputs[::-1] + [inputs[-1]], self.out)
        self.assertEqual(len(self.rows("sessions.csv")), 5)
        self.assertEqual(path.read_bytes(), original)
        rows = self.rows("sessions.csv")
        self.assertEqual(rows[-1]["voluntary_after_departure_s"], "299.0")
        self.assertEqual(rows[-1]["scenic_stops"], "0")
        self.assertIn("04:59", html.read_text(encoding="utf-8"))
        for output in self.out.iterdir():
            contents = output.read_text(encoding="utf-8-sig")
            self.assertNotIn("PrivateName", contents)
            self.assertNotIn("<script", contents)
            self.assertNotIn("https://", contents)

    def test_invalid_inputs(self):
        for data in ("", "unsupported\n", "elapsed_seconds,event,stop_type\n",
                     "elapsed_seconds,event,stop_type\n0,start,\nnan,use,\n",
                     "elapsed_seconds,event,stop_type\n3,start,\n2,exit,\n",
                     "elapsed_seconds,event,stop_type\n0,start,\n3,=SUM(1),\n"):
            with self.assertRaises(ValueError):
                report.read_events(data.encode())
        self.out.mkdir()
        log = self.out / "sessions.csv"
        log.write_text(example(), encoding="utf-8")
        with self.assertRaises(ValueError):
            report.build([log], self.out)
        self.assertEqual(log.read_text(encoding="utf-8"), example())


if __name__ == "__main__":
    unittest.main()
