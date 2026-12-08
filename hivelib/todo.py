"""Floating todo pane: the `todo` list above an input line.

Input lines matching a shorthand run the `todo` CLI directly; anything else goes
to a headless small Claude model with the todo skill. All jobs run one at a time
on a worker thread, because the `todo` data file has no locking.
"""
from __future__ import annotations

import curses
import os
import queue
import re
import shutil
import subprocess
import threading

MODEL = os.environ.get("HIVE_TODO_MODEL", "haiku")
HINT = "+1/2/3 <text> add · - <id> done · <id> p1/2/3 priority · else → claude · Esc close"

_ADD = re.compile(r"^\+([123])\s+(.+)$")
_DONE = re.compile(r"^-\s*(\d+)$")
_PRIORITY = re.compile(r"^(\d+)\s+p([123])$")


def parse_shorthand(line: str) -> list[str] | None:
    """`todo` argv for a shorthand line, or None if the line is for the model."""
    line = line.strip()
    if m := _ADD.match(line):
        return ["add", m.group(2).strip(), "--priority", f"p{m.group(1)}"]
    if m := _DONE.match(line):
        return ["done", m.group(1)]
    if m := _PRIORITY.match(line):
        return ["edit", m.group(1), "--priority", f"p{m.group(2)}"]
    return None


def model_argv(request: str) -> list[str]:
    # The prompt goes before the flags: --allowedTools takes a variable number
    # of values and would otherwise consume the prompt as a tool name.
    return ["claude", "-p",
            f"/todo {request}\n\nYou are running headless: nobody can answer a "
            "question. If a request is ambiguous, change nothing and say which "
            "items matched. Reply with one short line.",
            "--model", MODEL, "--allowedTools", "Bash(todo:*)"]


def _run(argv: list[str]) -> tuple[bool, str]:
    try:
        p = subprocess.run(argv, capture_output=True, text=True, stdin=subprocess.DEVNULL)
    except OSError as e:
        return False, str(e)
    out = (p.stdout.strip() or p.stderr.strip()).splitlines()
    return p.returncode == 0, (out[-1] if out else "")


def _list_lines() -> list[str]:
    p = subprocess.run(["todo", "list", "--all"], capture_output=True, text=True)
    return (p.stdout or p.stderr).rstrip("\n").splitlines()


class Pane:
    def __init__(self) -> None:
        self.lines = _list_lines()
        self.changed: set[str] = set()
        self.status = ""
        self.buf = ""
        self.pending = 0
        self.jobs: queue.Queue[str] = queue.Queue()
        self.lock = threading.Lock()
        threading.Thread(target=self._worker, daemon=True).start()

    def _worker(self) -> None:
        while True:
            line = self.jobs.get()
            argv = parse_shorthand(line)
            if argv is None:
                with self.lock:
                    self.status = f"claude: {line}"
                ok, msg = _run(model_argv(line))
            else:
                ok, msg = _run(["todo", *argv])
            new = _list_lines()
            with self.lock:
                self.changed = set(new) - set(self.lines)
                self.lines = new
                self.pending -= 1
                self.status = ("" if ok else "error: ") + msg

    def submit(self) -> None:
        line = self.buf.strip()
        self.buf = ""
        if line:
            with self.lock:
                self.pending += 1
            self.jobs.put(line)

    def draw(self, scr: curses.window) -> None:
        scr.erase()
        h, w = scr.getmaxyx()
        with self.lock:
            lines, changed, status, pending = self.lines, self.changed, self.status, self.pending
        for y, line in enumerate(lines[: max(0, h - 4)]):
            attr = curses.color_pair(1) | curses.A_BOLD if line in changed else 0
            scr.addnstr(y, 0, line, w - 1, attr)
        busy = f"[{pending} running] " if pending else ""
        scr.addnstr(h - 3, 0, busy + status, w - 1, curses.color_pair(2))
        scr.addnstr(h - 2, 0, HINT, w - 1, curses.A_DIM)
        prompt = "> " + self.buf
        scr.addnstr(h - 1, 0, prompt[-(w - 1):], w - 1)
        scr.move(h - 1, min(len(prompt), w - 2))
        scr.refresh()


def _loop(scr: curses.window) -> int:
    curses.use_default_colors()
    curses.init_pair(1, curses.COLOR_GREEN, -1)
    curses.init_pair(2, curses.COLOR_YELLOW, -1)
    scr.timeout(200)
    pane = Pane()
    armed_quit = False
    while True:
        pane.draw(scr)
        try:
            ch = scr.get_wch()
        except curses.error:
            continue
        if ch == "\x1b":
            if pane.pending and not armed_quit:
                armed_quit = True
                pane.status = "jobs still running; Esc again to close and abandon them"
                continue
            return 0
        armed_quit = False
        if ch in ("\n", "\r", curses.KEY_ENTER):
            pane.submit()
        elif ch in ("\x7f", "\b", curses.KEY_BACKSPACE):
            pane.buf = pane.buf[:-1]
        elif ch == "\x15":
            pane.buf = ""
        elif isinstance(ch, str) and ch.isprintable():
            pane.buf += ch


def main() -> int:
    if not shutil.which("todo"):
        print("todo is not on PATH (install ooshka/tooling)")
        input("(press Enter to close) ")
        return 1
    os.environ.setdefault("ESCDELAY", "25")
    try:
        return curses.wrapper(_loop)
    except KeyboardInterrupt:
        return 0
