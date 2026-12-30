#!/usr/bin/env python3
"""Receives Ferrule's opt-in usage counts and shows them on one page.

Kept: which random IDs were seen on which day, with app version and platform,
and separately how often each screen, action and option came up that day. The
two aren't linked, so what one phone did can't be looked up. IP addresses
aren't read or stored here, and nginx has its access log off for this site.
IDs are deleted after 62 days; the daily and monthly totals stay.
"""
import json
import os
import re
import sqlite3
import threading
from datetime import datetime, timedelta, timezone
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DB = os.environ.get("USAGE_DB", "usage.db")
PORT = int(os.environ.get("USAGE_PORT", "8790"))
KEEP_DAYS = 62
MAX_BODY = 32_768
MAX_ITEMS = 300
MAX_NAMES_PER_DAY = 500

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
<h1>Ferrule usage</h1><p>Only phones that opted in. Days are UTC. IDs change each month,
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
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self.reply(200, b"ok")
        elif self.path == "/":  # nginx asks for a password first
            self.reply(200, dashboard(self.server.db).encode(), "text/html")
        else:
            self.reply(404)

    def do_POST(self):
        run = {"/v1/usage": record, "/v1/forget": forget}.get(self.path)
        try:
            size = int(self.headers.get("Content-Length", ""))
        except ValueError:
            size = -1
        if run is None or not 0 <= size <= MAX_BODY:
            self.close_connection = True
            return self.reply(404 if run is None else 413)
        try:
            body = json.loads(self.rfile.read(size))
        except (ValueError, RecursionError):
            return self.reply(400)
        self.reply(204 if run(self.server.db, body) else 400)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.db = connect()
    server.serve_forever()
