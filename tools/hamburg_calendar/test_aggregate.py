"""Small overlapping snapshots with one contradiction and one late report."""
import gzip
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

if __package__:
    from . import aggregate, winter
else:
    import aggregate
    import winter


class MergeTest(unittest.TestCase):
    def test_calendar_overlap(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            (folder / "jobs").mkdir()
            catalog = folder / "campaign/assets/drive/hamburg.json"
            catalog.parent.mkdir(parents=True)
            catalog.write_text('{"lanes":[[123,"A12"]]}')
            (folder / "campaign/SHA256SUMS").write_text("frozen")
            # Reports from Silvester are downloaded twice on New Year's Day.
            slots = [j["slot"] for j in winter.plan() if j["public_holiday"] == "Neujahr"]
            onset = int(winter.datetime(2026, 12, 31, 23, 55, tzinfo=winter.BERLIN).timestamp())
            for i, slot in enumerate(slots[:2]):
                result = folder / "results" / slot
                result.mkdir(parents=True)
                (folder / "jobs" / (slot + ".json")).write_text(json.dumps({"status": "complete"}))
                (result / "completed").touch()
                (result / "campaign.sha256").write_text("frozen")
                (result / "predictions.csv").write_text(
                    "stream,phase,onset,received,base,corrected,target\n"
                    f"123,1,{onset},{onset+1},{onset+37},{onset+38},{onset+40}\n"
                    f"123,3,{onset+40},{onset+42},{onset+70},{onset+69},{onset+65+i}\n"
                    f"123,1,{onset+80},{onset+100},,,{onset+99}\n"
                    f"123,3,{onset+500},{onset+501},,,{onset+512}\n")
                with gzip.open(result / "episodes.txt.gz", "wt") as f:
                    for replica in range(2):
                        f.write(f"123 {replica} {onset * 1000000} 8 " +
                                "1 " * 15 + "-999 " * len(aggregate.CASE) + "\n")
            db = sqlite3.connect(":memory:")
            self.addCleanup(db.close)
            self.assertEqual(aggregate.combine(db, folder), 2)
            records = db.execute("SELECT slot,hour,weekday_iso,eve,public_holiday,school_break "
                                 "FROM timing ORDER BY onset_us").fetchall()
            self.assertEqual(records, [(slots[0], 23, 4, "Silvester", None, 1),
                                       (slots[0], 0, 5, None, "Neujahr", 1)])
            self.assertEqual(db.execute("SELECT observed,paired,mae_before,mae_after FROM scores "
                                        "WHERE category='eve'").fetchone(), (1, 1, 3, 2))
            self.assertEqual(db.execute("SELECT sum(cars),count(d) FROM episodes").fetchone(),
                             (16, 0))


if __name__ == "__main__":
    unittest.main()
