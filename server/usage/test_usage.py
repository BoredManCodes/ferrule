import os
import tempfile
import unittest
from datetime import date

import usage


def batch(pid="a" * 32, **kw):
    return {"id": pid, "version": "1.2.14", "platform": "android",
            "items": {"screen:/tickets/:id": [3, 1]}, **kw}


class UsageTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        usage.DB = os.path.join(self.dir.name, "t.db")
        self.db = usage.connect()

    def tearDown(self):
        self.db.close()
        self.dir.cleanup()

    def one(self, sql):
        return self.db.execute(sql).fetchone()

    def test_counts_add_up_and_phones_count_once(self):
        self.assertTrue(usage.record(self.db, batch()))
        self.assertTrue(usage.record(self.db, batch(items={"screen:/tickets/:id": [2, 0]})))
        self.assertTrue(usage.record(self.db, batch("b" * 32)))
        self.assertEqual(self.one("SELECT times, phones FROM counts"), (8, 2))
        self.assertEqual(self.one("SELECT COUNT(*) FROM seen")[0], 2)
        self.assertEqual({r[0] for r in self.db.execute("SELECT phones FROM totals")}, {2})

    def test_refuses_anything_the_app_would_not_send(self):
        bad = [None, [], {}, batch("nope"), batch(version="x"), batch(platform="toaster"),
               batch(items={}), batch(items={"screen:/a b": [1, 1]}), batch(items={"note:x": [1, 1]}),
               batch(items={"action:x": [True, 1]}), batch(items={"action:x": [1, 2]}),
               batch(items={"action:x": 1}), batch(items={"action:<b>": [1, 1]})]
        for b in bad:
            self.assertFalse(usage.record(self.db, b), b)
        self.assertEqual(self.one("SELECT COUNT(*) FROM counts")[0], 0)

    def test_old_ids_go_and_totals_stay(self):
        usage.record(self.db, batch(), day=date(2020, 1, 5))
        usage.record(self.db, batch("b" * 32))
        self.assertEqual(self.one("SELECT COUNT(*) FROM seen WHERE day<'2021'")[0], 0)
        self.assertEqual(self.one("SELECT phones FROM totals WHERE period='2020-01'")[0], 1)

    def test_forget_drops_the_id(self):
        usage.record(self.db, batch())
        self.assertTrue(usage.forget(self.db, {"id": "a" * 32}))
        self.assertEqual(self.one("SELECT COUNT(*) FROM seen")[0], 0)
        self.assertFalse(usage.forget(self.db, {"id": "%"}))

    def test_dashboard_renders(self):
        self.assertIn("Nothing yet", usage.dashboard(self.db))
        usage.record(self.db, batch(items={"action:ticketReply": [1, 1], "setting:theme:dark": [1, 1]}))
        page = usage.dashboard(self.db)
        self.assertIn("ticketReply", page)
        self.assertIn("theme:dark", page)


if __name__ == "__main__":
    unittest.main()
