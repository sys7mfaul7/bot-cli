# Integrations

All of these read the registry at run time, so adding or removing a bot needs no config edits.

## Waybar

One module for every bot on the host:

```jsonc
"modules-left": [ "...", "custom/bots" ],
"custom/bots": {
  "exec": "$HOME/.local/bin/bot waybar",
  "return-type": "json", "interval": 5, "signal": 15,
  "format": "{}", "tooltip": true, "escape": false,
  "on-click": "$HOME/.local/bin/bot menu",
  "on-click-right": "$HOME/.local/bin/bot lock-all"
}
```

Classes: `empty` (no bots: text is empty, so the module hides), `locked`, `unlocked`, plus `desktop`
when at least one bot desktop is running. `bot` sends `SIGRTMIN+15` after changes.

```css
#custom-bots { padding: 0 6px 0 4px; }
#custom-bots.empty { padding: 0; margin: 0; min-width: 0; }
#custom-bots.locked { color: #848ea4; }
#custom-bots.unlocked { color: #e0af68; }
#custom-bots.desktop.locked { color: #4a8cff; }
```

## dmenu / bemenu panels

* `bot rows` prints `KEY<TAB>LABEL` lines: one summary row (`bot:menu`) and one `access:<id>` row per
  bot that currently has full access. Dispatch `bot:menu` to `bot menu` and `access:<id>` to your
  access toggle.
* `bot services` prints one line per bot desktop in a `name port kind expect key=value...` format
  (`botdesk=<id> hide_down=yes`), suitable for a service-registry panel that hides rows while down.

## Start-up script

```sh
for b in $(bot list --ids --with autostart); do bot-desktop "$b" start; done
```

## herdr

`bot herdr status` prints the plan; `bot herdr sync [--group G] [--run]` creates one workspace per group
and one tab per bot. Existing workspaces, tabs and sessions are never closed.

## Window rules (niri example)

```kdl
window-rule {
    match app-id=r#"^com\.example\.hermes\.[a-z0-9][a-z0-9_-]*$"#
    open-floating true
}
```

## Python helpers

`botreg.py` (in this directory, installed to `~/.local/share/bot-cli/integrations/`) reads the registry
with the standard library only:

```python
import os, sys
sys.path.append(os.path.expanduser("~/.local/share/bot-cli/integrations"))
import botreg
botreg.ids(need="matrix")      # enabled bots with [matrix] enabled = true
botreg.present()               # False when this host has no registry at all
```

The registry is also strict TOML, so Python 3.11+ can read it with `tomllib`:

```python
import os, tomllib
reg = os.path.expanduser("~/.config/bots/bots.d")
bots = [tomllib.load(open(os.path.join(reg, f), "rb")) for f in sorted(os.listdir(reg)) if f.endswith(".toml")]
```

A sandbox wrapper that only accepts registered ids should fail closed: when an entry cannot be read,
that bot's commands should not run.
