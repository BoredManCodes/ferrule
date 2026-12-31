#!/usr/bin/env python3
"""Receives Ferrule's opt-in usage counts and shows them on one page.

Kept: which random IDs were seen on which day, with app version and platform,
and separately how often each screen, action and option came up that day. The
two aren't linked, so what one phone did can't be looked up. IP addresses
aren't read or stored here, and nginx has its access log off for this site.
IDs are deleted after 62 days; the daily and monthly totals stay.

Also keeps the feedback people write in the app: what they typed, the page
they were on, a screenshot and a way to reach them if they added one. It has
no usage ID, so it can't be tied to the counts. It stays until deleted here.
"""
import base64
import binascii
import json
import os
import re
import sqlite3
import threading
from datetime import datetime, timedelta, timezone
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

DB = os.environ.get("USAGE_DB", "usage.db")
PORT = int(os.environ.get("USAGE_PORT", "8790"))
KEEP_DAYS = 62
MAX_BODY = 32_768
MAX_ITEMS = 300
MAX_NAMES_PER_DAY = 500

MAX_FEEDBACK_BODY = 4_500_000
MAX_SHOT = 3_000_000
MAX_FEEDBACK_PER_DAY = 200
MAX_SHOTS_TOTAL = 1_000_000_000
KINDS = {"bug": "Bugs", "wrong": "Wrong info", "idea": "Ideas", "other": "Other"}
CONTACTS = {"forum": "ITFlow forum", "email": "Email"}
PAGE = re.compile(r"[A-Za-z0-9_/:-]{1,80}")
PNG = b"\x89PNG\r\n\x1a\n"

ID = re.compile(r"[0-9a-f]{32}")
NAME = re.compile(r"(screen|action|setting):[A-Za-z0-9_/:-]{1,60}")
VERSION = re.compile(r"[0-9]{1,4}(\.[0-9]{1,4}){1,3}")
PLATFORMS = {"android", "ios", "windows", "macos", "linux"}

lock = threading.Lock()


def connect():
    db = sqlite3.connect(DB, check_same_thread=False)
    db.executescript("""
        PRAGMA journal_mode=WAL;
        PRAGMA secure_delete=ON;
        CREATE TABLE IF NOT EXISTS seen(
            day TEXT, id TEXT, version TEXT, platform TEXT, PRIMARY KEY(day, id));
        CREATE TABLE IF NOT EXISTS counts(
            day TEXT, name TEXT, times INTEGER, phones INTEGER, PRIMARY KEY(day, name));
        CREATE TABLE IF NOT EXISTS totals(
            period TEXT PRIMARY KEY, phones INTEGER);
        CREATE TABLE IF NOT EXISTS feedback(
            id INTEGER PRIMARY KEY, at TEXT, kind TEXT, message TEXT, page TEXT,
            version TEXT, platform TEXT, contact_kind TEXT, contact TEXT,
            shot BLOB, done INTEGER DEFAULT 0);
    """)
    return db


def today():
    return datetime.now(timezone.utc).date()


def clean(body):
    """The parts of a request worth keeping, or None if it isn't from the app."""
    if not isinstance(body, dict):
        return None
    pid, version = body.get("id"), body.get("version")
    platform, items = body.get("platform"), body.get("items")
    if not (isinstance(pid, str) and ID.fullmatch(pid)):
        return None
    if not (isinstance(version, str) and VERSION.fullmatch(version)):
        return None
    if platform not in PLATFORMS or not isinstance(items, dict):
        return None
    if not 0 < len(items) <= MAX_ITEMS:
        return None
    out = []
    for name, v in items.items():
        if not NAME.fullmatch(name) or not isinstance(v, list) or len(v) != 2:
            return None
        if any(type(n) is not int for n in v):
            return None
        if not 1 <= v[0] <= 10_000 or v[1] not in (0, 1):
            return None
        out.append((name, v[0], v[1]))
    return pid, version, platform, out


def record(db, body, day=None):
    ok = clean(body)
    if ok is None:
        return False
    pid, version, platform, items = ok
    day = (day or today()).isoformat()
    with lock, db:
        db.execute(
            "INSERT INTO seen VALUES(?,?,?,?) ON CONFLICT(day, id) "
            "DO UPDATE SET version=excluded.version", (day, pid, version, platform))
        known = {r[0] for r in db.execute("SELECT name FROM counts WHERE day=?", (day,))}
        for name, times, first in items:
            if name not in known:
                if len(known) >= MAX_NAMES_PER_DAY:
                    continue
                known.add(name)
            db.execute(
                "INSERT INTO counts VALUES(?,?,?,?) ON CONFLICT(day, name) DO UPDATE "
                "SET times=times+excluded.times, phones=phones+excluded.phones",
                (day, name, times, first))
        for period in (day, day[:7]):
            db.execute(
                "INSERT INTO totals SELECT ?, COUNT(DISTINCT id) FROM seen "
                "WHERE substr(day, 1, ?)=? ON CONFLICT(period) DO UPDATE SET "
                "phones=max(phones, excluded.phones)", (period, len(period), period))
        db.execute("DELETE FROM seen WHERE day < ?",
                   ((today() - timedelta(days=KEEP_DAYS)).isoformat(),))
    return True


def forget(db, body):
    pid = body.get("id") if isinstance(body, dict) else None
    if not (isinstance(pid, str) and ID.fullmatch(pid)):
        return False
    with lock, db:
        db.execute("DELETE FROM seen WHERE id=?", (pid,))
    return True


def clean_feedback(body):
    """A feedback item as a row, or None if it isn't from the app."""
    if not isinstance(body, dict):
        return None
    kind, message = body.get("kind"), body.get("message")
    page, version = body.get("page"), body.get("version")
    contact_kind, contact = body.get("contact_kind"), body.get("contact")
    shot = body.get("screenshot")
    if not all(isinstance(x, str) for x in (kind, body.get("platform"))) \
            or not isinstance(contact_kind, (str, type(None))):
        return None
    if kind not in KINDS or body.get("platform") not in PLATFORMS:
        return None
    if not isinstance(message, str) or not 0 < len(message.strip()) <= 5000:
        return None
    if not (isinstance(page, str) and PAGE.fullmatch(page)):
        return None
    if not (isinstance(version, str) and VERSION.fullmatch(version)):
        return None
    if contact_kind is None:
        contact = None
    elif contact_kind not in CONTACTS or not isinstance(contact, str) \
            or not 0 < len(contact.strip()) <= 200:
        return None
    else:
        contact = contact.strip()
    if shot is not None:
        try:
            shot = base64.b64decode(shot, validate=True)
        except (TypeError, ValueError, binascii.Error):
            return None
        if not shot.startswith(PNG) or len(shot) > MAX_SHOT:
            return None
    return (kind, message.strip(), page, version, body["platform"],
            contact_kind, contact, shot)


def add_feedback(db, body):
    row = clean_feedback(body)
    if row is None:
        return False
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M")
    with lock, db:
        count, = db.execute("SELECT COUNT(*) FROM feedback WHERE substr(at, 1, 10)=?",
                            (now[:10],)).fetchone()
        size, = db.execute("SELECT COALESCE(SUM(LENGTH(shot)), 0) FROM feedback").fetchone()
        if count >= MAX_FEEDBACK_PER_DAY or size >= MAX_SHOTS_TOTAL:
            return None  # Full. The app says to try later.
        db.execute(
            "INSERT INTO feedback(at, kind, message, page, version, platform, "
            "contact_kind, contact, shot) VALUES(?,?,?,?,?,?,?,?,?)", (now, *row))
    return True


def feedback_page(db, kind=None, done=False):
    with lock:
        counts = dict(db.execute(
            "SELECT kind, COUNT(*) FROM feedback WHERE done=? GROUP BY 1", (done,)))
        rows = db.execute(
            "SELECT id, at, kind, message, page, version, platform, contact_kind, "
            "contact, shot IS NOT NULL FROM feedback WHERE done=? ORDER BY id DESC",
            (done,)).fetchall()
    state = "&done=1" if done else ""

    def tab(href, label, on):
        return f'<a href="{href}"{" class=on" if on else ""}>{escape(label)}</a>'
    tabs = tab("?" + state[1:], f"All {sum(counts.values())}", kind is None) + "".join(
        tab(f"?kind={k}{state}", f"{v} {counts.get(k, 0)}", kind == k) for k, v in KINDS.items())
    other = tab("?" if done else "?done=1", "Open items" if done else "Done items", False)
    out = []
    for k, title in KINDS.items():
        items = [r for r in rows if r[2] == k]
        if not items or kind not in (None, k):
            continue
        out.append(f"<h2>{title}</h2>")
        for (n, at, _, message, page, version, platform, ck, contact, shot) in items:
            reach = f" · {CONTACTS[ck]}: <b>{escape(contact)}</b>" if ck else ""
            picture = (f'<a href="/feedback/{n}.png"><img loading="lazy" alt="Screenshot" '
                       f'src="/feedback/{n}.png"></a>') if shot else ""
            verb = "reopen" if done else "done"
            out.append(
                f'<article><p class="m">{escape(message)}</p>{picture}<p class="d">{at} UTC · '
                f"{escape(page)} · {escape(version)} on {escape(platform)}{reach}</p>"
                f'<form method="post" action="/feedback/{n}/{verb}"><button>'
                f'{"Reopen" if done else "Mark done"}</button></form>'
                f'<details><summary>Delete</summary><form method="post" '
                f'action="/feedback/{n}/delete"><button>Delete for good</button></form>'
                f"</details></article>")
    return f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>Ferrule feedback</title><style>
:root{{color-scheme:light dark}}body{{font:15px/1.45 system-ui;margin:0 auto;max-width:800px;padding:24px}}
h1{{font-size:24px;margin:0 0 12px}}h2{{font-size:16px;margin:28px 0 8px}}
nav a{{display:inline-block;padding:4px 10px;margin:0 4px 4px 0;border:1px solid #8886;border-radius:6px;color:inherit;text-decoration:none}}
nav .on{{background:#4f46e5;color:#fff}}article{{border-top:1px solid #8886;padding:12px 0}}
.m{{white-space:pre-wrap;overflow-wrap:anywhere;margin:0 0 8px}}.d{{opacity:.75;font-size:13px;overflow-wrap:anywhere}}
img{{max-width:100%;max-height:360px;border:1px solid #8886;border-radius:6px}}
form,details{{display:inline-block;margin-right:12px;vertical-align:top}}</style>
<p><a href="/">Usage</a></p><h1>Ferrule feedback{", done" if done else ""}</h1>
<nav>{tabs}{other}</nav>{"".join(out) or "<p>Nothing here.</p>"}</html>"""


def table(title, head, rows):
    if not rows:
        return f"<section><h2>{title}</h2><p>Nothing yet.</p></section>"
    top = max((r[1] for r in rows), default=1) or 1
    h = "".join(f"<th>{escape(x)}</th>" for x in head)
    b = "".join(
        f'<tr><td>{escape(str(r[0]))}<i style="width:{100 * r[1] / top:.0f}%"></i></td>'
        + "".join(f"<td>{c}</td>" for c in r[1:]) + "</tr>" for r in rows)
    return f"<section><h2>{title}</h2><table><tr>{h}</tr>{b}</table></section>"


def dashboard(db):
    t = today()
    since = (t - timedelta(days=29)).isoformat()
    with lock:
        waiting, = db.execute("SELECT COUNT(*) FROM feedback WHERE done=0").fetchone()
        total = dict(db.execute("SELECT period, phones FROM totals"))
        week = db.execute("SELECT COUNT(DISTINCT id) FROM seen WHERE day>=?",
                          ((t - timedelta(days=6)).isoformat(),)).fetchone()[0]

        def group(col):
            return db.execute(
                f"SELECT {col}, COUNT(DISTINCT id) n FROM seen WHERE day>=? "
                f"GROUP BY 1 ORDER BY n DESC", ((t - timedelta(days=6)).isoformat(),)).fetchall()
        versions, platforms = group("version"), group("platform")

        def names(kind):
            return [(n.split(":", 1)[1], times, phones) for n, times, phones in db.execute(
                "SELECT name, SUM(times) s, SUM(phones) FROM counts WHERE day>=? AND "
                "name LIKE ? GROUP BY 1 ORDER BY s DESC", (since, kind + ":%"))]
        screens, actions = names("screen"), names("action")
        settings = [(n.split(":", 1)[1], phones) for n, phones in db.execute(
            "SELECT name, SUM(phones) s FROM counts WHERE day>=? AND name LIKE 'setting:%' "
            "GROUP BY 1 ORDER BY 1", (since,))]
    days = [(t - timedelta(days=i)).isoformat() for i in range(30)]
    months = sorted((p for p in total if len(p) == 7), reverse=True)[:12]
    big = "".join(f"<div><b>{n}</b>{escape(label)}</div>" for n, label in (
        (total.get(t.isoformat(), 0), "today"), (week, "last 7 days"),
        (total.get(t.isoformat()[:7], 0), "this month")))
    used = ["", "times", "phone-days"]
    return f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>Ferrule usage</title><style>
:root{{color-scheme:light dark}}body{{font:15px/1.45 system-ui;margin:0 auto;max-width:1100px;padding:24px}}
.big{{display:flex;gap:40px;margin:16px 0 28px}}.big b{{display:block;font-size:40px;line-height:1.1}}
main{{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:28px;align-items:start}}
h1{{font-size:24px;margin:0}}h2{{font-size:16px;margin:0 0 6px}}table{{width:100%;border-collapse:collapse}}
th{{font-weight:400;opacity:.65}}td,th{{padding:4px 6px;text-align:right}}td:first-child,th:first-child{{text-align:left;width:70%;overflow-wrap:anywhere}}
i{{display:block;height:3px;background:#4f46e5;border-radius:2px}}</style>
<h1>Ferrule usage</h1><p><a href="/feedback">Feedback, {waiting} open</a></p><p>Only phones that opted in. Days are UTC. IDs change each month,
so the 7-day count runs high in the first week of a month.</p><div class="big">{big}</div><main>
{table("Active phones by month", ["", "phones"], [(m, total[m]) for m in months])}
{table("Active phones by day", ["", "phones"], [(d, total[d]) for d in days if d in total])}
{table("Screens, 30 days", used, screens)}
{table("Actions, 30 days", used, actions)}
{table("Options, 30 days", ["", "phone-days"], settings)}
{table("App version, 7 days", ["", "phones"], versions)}
{table("Platform, 7 days", ["", "phones"], platforms)}
</main></html>"""


class Handler(BaseHTTPRequestHandler):
    server_version, sys_version = "ferrule-usage", ""
    timeout = 10

    def reply(self, code, body=b"", kind="text/plain"):
        self.send_response(code)
        if not kind.startswith("image/"):
            kind += "; charset=utf-8"
        self.send_header("Content-Type", kind)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; img-src 'self'; "
                         "style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self.reply(200, b"ok")
        elif self.path == "/":  # nginx asks for a password first
            self.reply(200, dashboard(self.server.db).encode(), "text/html")
        elif urlsplit(self.path).path == "/feedback":
            q = parse_qs(urlsplit(self.path).query)
            kind = q.get("kind", [None])[0]
            self.reply(200, feedback_page(
                self.server.db, kind if kind in KINDS else None, "done" in q).encode(), "text/html")
        elif m := re.fullmatch(r"/feedback/([0-9]{1,9})\.png", self.path):
            with lock:
                row = self.server.db.execute(
                    "SELECT shot FROM feedback WHERE id=?", (int(m[1]),)).fetchone()
            self.reply(200, row[0], "image/png") if row and row[0] else self.reply(404)
        else:
            self.reply(404)

    def change(self, number, verb):
        """The buttons on the feedback page."""
        # The browser sends the password by itself, so another site could
        # press these. Only take them from this page.
        if self.headers.get("Sec-Fetch-Site") != "same-origin":
            return self.reply(403)
        with lock, self.server.db as db:
            if verb == "delete":
                db.execute("DELETE FROM feedback WHERE id=?", (number,))
            else:
                db.execute("UPDATE feedback SET done=? WHERE id=?", (verb == "done", number))
        self.send_response(303)
        self.send_header("Location", "/feedback" + ("?done=1" if verb == "reopen" else ""))
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self):
        if m := re.fullmatch(r"/feedback/([0-9]{1,9})/(done|reopen|delete)", self.path):
            self.close_connection = True
            return self.change(int(m[1]), m[2])
        run = {"/v1/usage": record, "/v1/forget": forget,
               "/v1/feedback": add_feedback}.get(self.path)
        most = MAX_FEEDBACK_BODY if run is add_feedback else MAX_BODY
        try:
            size = int(self.headers.get("Content-Length", ""))
        except ValueError:
            size = -1
        if run is None or not 0 <= size <= most:
            self.close_connection = True
            return self.reply(404 if run is None else 413)
        try:
            body = json.loads(self.rfile.read(size))
        except (ValueError, RecursionError):
            return self.reply(400)
        ok = run(self.server.db, body)
        self.reply(503 if ok is None else 204 if ok else 400)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.db = connect()
    server.serve_forever()
