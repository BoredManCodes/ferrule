import base64
import http.client
import json
import os
import tempfile
import threading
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

    def note(self, **kw):
        return {"kind": "bug", "message": "It broke", "page": "/tickets/:id",
                "version": "1.2.17", "platform": "ios", **kw}

    def test_feedback_is_kept_and_sorted(self):
        shot = base64.b64encode(usage.PNG + b"x").decode()
        self.assertTrue(usage.add_feedback(self.db, self.note(kind="idea", message="More <b>")))
        self.assertTrue(usage.add_feedback(self.db, self.note(
            screenshot=shot, contact_kind="email", contact="a@example.com")))
        page = usage.feedback_page(self.db)
        self.assertLess(page.index("<h2>Bugs"), page.index("<h2>Ideas"))
        self.assertIn("More &lt;b&gt;", page)
        self.assertIn("a@example.com", page)
        self.assertEqual(page.count("<img"), 1)
        self.assertNotIn("It broke", usage.feedback_page(self.db, "idea"))
        self.assertIn("Feedback, 2 open", usage.dashboard(self.db))

    def test_feedback_refuses_what_the_app_would_not_send(self):
        bad = [None, [], {}, self.note(kind="x"), self.note(message=" "), self.note(message="x" * 5001),
               self.note(page="/a b"), self.note(platform="toaster"), self.note(version="x"),
               self.note(contact_kind="fax", contact="1"), self.note(contact_kind="email", contact=""),
               self.note(screenshot="!!"), self.note(screenshot=5),
               self.note(screenshot=base64.b64encode(b"<svg>").decode()),
               self.note(kind=[]), self.note(platform={}), self.note(contact_kind=[])]
        for b in bad:
            self.assertFalse(usage.add_feedback(self.db, b), b)
        self.assertEqual(self.one("SELECT COUNT(*) FROM feedback")[0], 0)

    def test_feedback_stops_when_full(self):
        for _ in range(usage.MAX_FEEDBACK_PER_DAY):
            usage.add_feedback(self.db, self.note())
        self.assertIsNone(usage.add_feedback(self.db, self.note()))

    def test_feedback_over_http(self):
        server = usage.ThreadingHTTPServer(("127.0.0.1", 0), usage.Handler)
        server.db = self.db
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

        def ask(method, path, body=None, headers={}):
            c = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
            c.request(method, path, body, headers)
            r = c.getresponse()
            out = r.status, r.getheader("Content-Type"), r.read()
            c.close()
            return out
        shot = base64.b64encode(usage.PNG + b"x" * 100_000).decode()
        self.assertEqual(ask("POST", "/v1/feedback", json.dumps(self.note(screenshot=shot)))[0], 204)
        self.assertEqual(ask("POST", "/v1/usage", "x" * 40_000)[0], 413)
        self.assertEqual(ask("GET", "/feedback/1.png")[:2], (200, "image/png"))
        self.assertEqual(ask("GET", "/feedback/2.png")[0], 404)
        self.assertEqual(ask("POST", "/feedback/1/delete")[0], 403)
        self.assertEqual(ask("POST", "/feedback/1/done", headers={"Sec-Fetch-Site": "cross-site"})[0], 403)
        mine = {"Sec-Fetch-Site": "same-origin"}
        self.assertEqual(ask("POST", "/feedback/1/done", headers=mine)[0], 303)
        self.assertNotIn(b"It broke", ask("GET", "/feedback")[2])
        self.assertIn(b"It broke", ask("GET", "/feedback?done=1")[2])
        self.assertEqual(ask("POST", "/feedback/1/delete", headers=mine)[0], 303)
        self.assertEqual(self.one("SELECT COUNT(*) FROM feedback")[0], 0)


if __name__ == "__main__":
    unittest.main()
