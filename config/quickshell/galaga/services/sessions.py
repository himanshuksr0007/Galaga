#!/usr/bin/env python3
# Claude Code session states for the bar (services/Sessions.qml).
# Run by Claude Code hooks (~/.claude/settings.json, see README) with the hook's JSON on
# stdin, or by the shell as `sessions.py ack` (seen: done -> idle) and
# `sessions.py prune` (drop sessions whose claude process is gone).
# State per session: working, ask (permission prompt or a question), done
# (finished, not seen yet), idle. Hooks run async, so an event older than the
# session's last one is dropped.
import fcntl
import json
import os
import sys
import time

_xdg = os.environ.get("XDG_CACHE_HOME") or ""
CACHE = os.path.join(_xdg if _xdg.startswith("/") else os.path.expanduser("~/.cache"), "galaga")
PATH = os.path.join(CACHE, "claude-sessions.json")
LOCK = PATH + ".lock"


def is_claude(pid):
    try:
        with open(f"/proc/{pid}/comm") as f:
            if f.read().strip() == "claude":
                return True
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            argv = [os.path.basename(a) for a in f.read().split(b"\0") if a]
            # native binary, or the npm install: node .../claude.js
            return bool(argv) and (argv[0] in (b"claude", b"claude.js")
                                   or (len(argv) > 1 and argv[1] in (b"claude", b"claude.js")))
    except OSError:
        return False


def claude_pid():
    # the hook runs under bash under claude; walk up to the first claude process
    pid = os.getppid()
    for _ in range(8):
        try:
            with open(f"/proc/{pid}/stat") as f:
                stat = f.read()
        except OSError:
            return 0
        if is_claude(pid):
            return pid
        pid = int(stat[stat.rindex(")") + 2:].split()[1])
        if pid <= 1:
            return 0
    return 0


def load():
    """(sessions, corrupt): corrupt forces a rewrite, or the file never heals."""
    try:
        with open(PATH) as f:
            data = json.load(f)
    except FileNotFoundError:
        return {}, False
    except (OSError, ValueError):
        return {}, True
    sessions = data.get("sessions") if isinstance(data, dict) else None
    if not isinstance(sessions, dict):
        return {}, True
    return {k: v for k, v in sessions.items() if isinstance(v, dict)}, False


def save(sessions):
    tmp = PATH + ".tmp"
    with open(tmp, "w") as f:
        json.dump({"sessions": sessions}, f)
    os.replace(tmp, PATH)


def hook(sessions, ev, now):
    sid = ev.get("session_id")
    name = ev.get("hook_event_name", "")
    if not sid:
        return False
    if name == "SessionEnd":
        return sessions.pop(sid, None) is not None
    s = sessions.get(sid)
    if s and now < s.get("at", 0):
        return False
    state = {
        "UserPromptSubmit": "working",
        "PostToolUse": "working",
        "PreToolUse": "ask",       # only matched for AskUserQuestion / ExitPlanMode
        "Notification": "ask",     # only matched for permission_prompt / elicitation_dialog
        "Stop": "done",
    }.get(name)
    if not s:
        cwd = ev.get("cwd") or ""
        s = sessions[sid] = {"name": os.path.basename(cwd.rstrip("/")) or "~",
                             "state": "idle", "born": now, "pid": claude_pid()}
    elif name == "SessionStart":
        # resume/clear/compact: keep the state, but refresh the pid -- a resumed
        # session is a new process, and prune would drop the stale pid at once
        s["pid"] = claude_pid()  # 0 = unknown: prune then keeps it by age, not by a dead pid
        s["at"] = now
        return True
    if state:
        s["state"] = state
    s["at"] = now
    return True


def main():
    os.makedirs(CACHE, exist_ok=True)
    cmd = sys.argv[1] if len(sys.argv) > 1 else "hook"
    ev = {}
    if cmd == "hook":
        try:
            ev = json.load(sys.stdin)
        except ValueError:
            return
    now = int(time.time() * 1000)
    with open(LOCK, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        sessions, corrupt = load()
        changed = False
        if cmd == "hook":
            changed = hook(sessions, ev, now)
        elif cmd == "ack":
            for s in sessions.values():
                if s.get("state") == "done":
                    s["state"] = "idle"
                    changed = True
        for sid in [k for k, s in sessions.items()
                    if (s.get("pid") and not is_claude(s["pid"]))
                    or (not s.get("pid") and now - s.get("at", 0) > 12 * 3600 * 1000)]:
            del sessions[sid]
            changed = True
        if changed or corrupt or not os.path.exists(PATH):
            save(sessions)


if __name__ == "__main__":
    main()
