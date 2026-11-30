"""botreg - read-only access to the bot-cli registry for Python integrations (stdlib only).

The registry is one strict-TOML file per bot in ~/.config/bots/bots.d/<id>.toml (written by `bot`).
This module never writes and never raises on a bad entry: an unreadable entry is skipped, so a
consumer that gates something on the registry fails closed for that bot.

    import sys; sys.path.insert(0, os.path.expanduser("~/.local/share/bot-cli/integrations"))
    import botreg
    botreg.present()                    # True when this host has a registry directory (even empty)
    botreg.ids(need="matrix")           # enabled bots with [matrix] enabled = true, sorted
    botreg.get("bot-1a2b3c")            # one entry as a nested dict, or None
    botreg.names(rec)                   # lowercase names a human may use for the bot

Command line (for shell scripts and tests):
    python3 botreg.py ids [--all] [--with sandbox|desktop|matrix|mood|autostart] [--group G]
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

GENERIC_MOODS = ("adoring", "tender", "playful", "wistful", "longing", "pouty", "curious", "hurt",
                 "annoyed", "jealous", "sad", "angry")
ID_RE = re.compile(r"[a-z0-9][a-z0-9_-]{1,31}")
_KV = re.compile(r"^([A-Za-z0-9_]+)\s*=\s*(.*?)\s*$")
_STR = re.compile(r'"((?:[^"\\]|\\.)*)"')


REG_DIR: Path | None = None   # set this to pin the directory (e.g. in a daemon whose $HOME differs)


def reg_dir() -> Path:
    if REG_DIR is not None:
        return Path(REG_DIR)
    d = os.environ.get("BOT_REGISTRY_DIR")
    if d:
        return Path(d)
    cfg = os.environ.get("BOT_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".config", "bots")
    return Path(cfg) / "bots.d"


def _unq(s: str) -> str:
    return re.sub(r"\\(.)", r"\1", s)


def _val(s: str):
    if s.startswith('"'):
        m = _STR.match(s)
        return _unq(m.group(1)) if m else ""
    if s.startswith("["):
        return [_unq(x) for x in _STR.findall(s)]
    if s in ("true", "false"):
        return s == "true"
    if re.fullmatch(r"-?[0-9]+", s):
        return int(s)
    return s


def parse(text: str) -> dict:
    """Strict TOML subset used by bot-cli: [table] headers, key = string|int|bool|string array."""
    root: dict = {}
    sec = root
    for ln in text.splitlines():
        ln = ln.strip()
        if not ln or ln.startswith("#"):
            continue
        if ln.startswith("[") and ln.endswith("]"):
            sec = root.setdefault(ln[1:-1].strip(), {})
            continue
        m = _KV.match(ln)
        if m:
            sec[m.group(1)] = _val(m.group(2))
    return root


def load(path) -> dict | None:
    p = Path(path)
    try:
        rec = parse(p.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError):
        return None
    rid = rec.get("id")
    if not isinstance(rid, str) or rid != p.stem or not ID_RE.fullmatch(rid):
        return None
    return rec


def present() -> bool:
    return reg_dir().is_dir()


def flag(rec: dict, section: str, key: str = "enabled", default: bool = False) -> bool:
    v = (rec.get(section) or {}).get(key, default) if section else rec.get(key, default)
    return v is True


def has(rec: dict, need: str | None) -> bool:
    if not need:
        return True
    if need == "autostart":
        return flag(rec, "desktop") and flag(rec, "desktop", "autostart")
    return flag(rec, need)


def display(rec: dict) -> str:
    return str(rec.get("name") or rec.get("id") or "")


def bots(need: str | None = None, enabled_only: bool = True, group: str | None = None) -> list[dict]:
    d = reg_dir()
    try:
        files = sorted(d.glob("*.toml"))
    except OSError:
        return []
    out = []
    for f in files:
        rec = load(f)
        if rec is None:
            continue
        if enabled_only and rec.get("enabled", True) is not True:
            continue
        if group and str(rec.get("group") or "default") != group:
            continue
        if has(rec, need):
            out.append(rec)
    out.sort(key=lambda r: (str(r.get("group") or "default"), display(r).lower(), r["id"]))
    return out


def ids(need: str | None = None, enabled_only: bool = True, group: str | None = None) -> list[str]:
    return [r["id"] for r in bots(need, enabled_only, group)]


def get(bot_id: str) -> dict | None:
    if not ID_RE.fullmatch(bot_id or ""):
        return None
    return load(reg_dir() / f"{bot_id}.toml")


def names(rec: dict) -> list[str]:
    """Lowercase id, display name, aliases and picture aliases (deduplicated, in that order)."""
    ui = rec.get("ui") or {}
    cand = [rec.get("id"), rec.get("name"), *(rec.get("aliases") or []), ui.get("character"),
            *(ui.get("picture_aliases") or [])]
    seen: list[str] = []
    for c in cand:
        c = str(c or "").strip().lower()
        if c and c not in seen:
            seen.append(c)
    return seen


def _main(argv: list[str]) -> int:
    if not argv or argv[0] not in ("ids", "names"):
        print(__doc__.strip().splitlines()[-1].strip(), file=sys.stderr)
        return 2
    need = group = None
    enabled_only = True
    a = argv[1:]
    while a:
        o = a.pop(0)
        if o == "--all":
            enabled_only = False
        elif o == "--with" and a:
            need = a.pop(0)
        elif o == "--group" and a:
            group = a.pop(0)
        else:
            print(f"botreg: unknown option {o}", file=sys.stderr)
            return 2
    for r in bots(need, enabled_only, group):
        print(r["id"] if argv[0] == "ids" else "%s\t%s" % (r["id"], "\t".join(names(r))))
    return 0


if __name__ == "__main__":
    sys.exit(_main(sys.argv[1:]))
