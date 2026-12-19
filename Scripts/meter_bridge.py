#!/usr/bin/env python3
"""Optional status-line command. Read a single JSON payload, save only meters."""
import hashlib
import json
import math
import os
import re
import stat
import sys
import time
from datetime import datetime
from pathlib import Path


def valid(value, limit):
    return type(value) in (int, float) and 0 <= value <= limit and math.isfinite(value)


def reset(value):
    if isinstance(value, str):
        try:
            dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
            if dt.tzinfo:
                value = dt.timestamp()
        except (ValueError, OverflowError, OSError):
            return 0
    return int(value) if valid(value, 253402300799) else 0


def parse(source, payload):
    record = {"ts": int(time.time()), "limits": []}
    limits = record["limits"]
    if source == "claude":
        rates = payload.get("rate_limits") or {}
        for name, key in (("five_hour", "5h"), ("seven_day", "7d")):
            item = rates.get(name) or {}
            used = item.get("used_percentage")
            if valid(used, 100):
                limits.append({"window": key, "remaining": 100 - used,
                               "reset": reset(item.get("resets_at"))})
    elif source == "antigravity":
        tier = payload.get("plan_tier")
        if tier in ("Pro", "Ultra"):
            record["tier"] = tier
        sid = payload.get("session_id")
        context = payload.get("context_window") or {}
        inp = context.get("total_input_tokens")
        out = context.get("total_output_tokens")
        if (isinstance(sid, str) and 0 < len(sid) <= 512
                and type(inp) is int and type(out) is int
                and min(inp, out) >= 0 and inp + out <= 10**15):
            record.update(session=hashlib.sha256(sid.encode()).hexdigest(),
                          input=inp, output=out)
        for key, item in (payload.get("quota") or {}).items():
            if (not re.fullmatch(r"[a-zA-Z0-9._-]{1,90}", key)
                    or not isinstance(item, dict) or item.get("disabled")):
                continue
            left = item.get("remaining_fraction")
            if valid(left, 1):
                limits.append({"window": key, "remaining": left * 100,
                               "reset": reset(item.get("reset_time"))})
            if len(limits) == 64:
                break
    return record if limits or "session" in record else None


def append(source, record):
    directory = Path.home()
    for name in (".tokendragon", source):
        directory = directory / name
        directory.mkdir(mode=0o700, exist_ok=True)
        if not stat.S_ISDIR(directory.lstat().st_mode):
            return
    path = directory / "status.jsonl"
    if path.is_symlink() or (path.exists() and not path.is_file()):
        return
    flags = os.O_APPEND | os.O_WRONLY | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
    data = (json.dumps(record, separators=(",", ":"), allow_nan=False) + "\n").encode()
    fd = os.open(path, flags | getattr(os, "O_BINARY", 0), 0o600)
    try:
        if stat.S_ISREG(os.fstat(fd).st_mode) and os.fstat(fd).st_nlink == 1:
            if hasattr(os, "fchmod"):
                os.fchmod(fd, 0o600)
            os.write(fd, data)
    finally:
        os.close(fd)


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("claude", "antigravity"):
        raise SystemExit("usage: meter_bridge.py claude|antigravity")
    source = sys.argv[1]
    data = sys.stdin.buffer.read(1048577)
    if len(data) > 1048576:
        return
    try:
        record = parse(source, json.loads(data))
        if record:
            append(source, record)
            print(" · ".join(
                f"{q['window']} {math.floor(q['remaining'])}%"
                for q in record["limits"][:4]))
    except (ValueError, TypeError, AttributeError, OSError, RecursionError, OverflowError):
        # Status commands must never print an input payload or exception text.
        return


if __name__ == "__main__":
    main()
