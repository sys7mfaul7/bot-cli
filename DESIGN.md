# bot-cli design

Status: v0.1 (phase 2). This document is generic; host-specific notes live outside the repo.

## 1. Goals

* One command (`bot`) is the only place a bot is created, renamed, edited, grouped, sandboxed, given a
  desktop, put on Matrix, archived and deleted.
* Every front-end (status bar, menus, panels, terminal multiplexer) reads the same registry at run time,
  so no script carries a hardcoded bot list.
* Every host is a **runner** with its own independent bots. The same code runs everywhere; host
  differences live only in `~/.config/bots/host.toml`.
* The registry is local today but shaped so a central manager can own it later (section 7).
* Every bot gets a sandbox **and** a desktop by default. Matrix is optional.
* Safety: archive instead of delete, backups before edits, atomic writes, no credentials read or printed,
  no privileged commands, nothing restarted that the owner runs by hand.

## 2. Identity: opaque ids

* `id` is generated at creation (`bot-` + 6 hex, e.g. `bot-3f9a1c`; prefix configurable) and never
  changes. It names every directory and state file:

  | Thing | Path |
  |---|---|
  | registry entry | `~/.config/bots/bots.d/<id>.toml` |
  | Hermes profile | `~/.hermes/profiles/<id>/` (`hermes -p <id>`) |
  | sandbox | `~/bots/<id>/{home,workspace,tmp,.term}` (mode 700) |
  | desktop | `~/.config/<id>-desktop/`, `~/.local/share/<id>-desktop/`, `~/.local/state/<id>-desktop/` |
  | access state | `~/.local/state/bot-access/<id>.json` |
  | archives | `~/.local/share/bot-cli/archive/<id>-<UTC-timestamp>/` |
  | pictures | `~/Pictures/<ui.character>/` (defaults to the id) |

* `name` is display only. `bot rename` changes `name`, keeps the old name in `aliases`, and updates the
  profile's UI title. Nothing moves.
* Every command accepts an id, a name or an alias (`bot resolve`).

### Legacy ids and `bot migrate-ids`

Bots adopted by `bot migrate` keep their existing directory name as their id (`legacy = true`) so
their live data is not moved. `bot migrate-ids --plan` prints, per legacy bot, every move and config
rewrite needed to switch it to an opaque id:

* `mv` of profile, sandbox, desktop dirs, access state and registry entry to the new id;
* `hermes profile rename <old> <new>` (migrates session/routing identity; the gateway must reload);
* `command_wrapper` / `cwd` / `cdp_url` rewritten; old wrapper names re-pointed;
* a Matrix user id cannot be renamed, so it is kept and mapped to the new bot id.

`--apply` is intentionally not implemented yet: it needs the bot and its desktop stopped, and the
owner's approval per bot.

## 3. Registry

### 3.1 `~/.config/bots/host.toml` (local, never committed; see `examples/host.toml.example`)

Host name (from `/etc/hostname`), paths (`bots_root`, `hermes_home`, `pictures`), the default
template bot for `create`, id prefix, Waybar signal numbers, desktop port pools
(`[ports] vnc_min/max cdp_min/max cdp_offset`), helper command names (`[cmd]`), non-secret Matrix
settings (`[matrix] server_name lounge_config`) and `[sync] manager` (empty = local only).

### 3.2 `~/.config/bots/bots.d/<id>.toml` (see `examples/bot.toml.example`)

Strict TOML subset (strings, integers, booleans, string arrays), mode 600, written atomically by `bot`
and readable by `tomllib`. Top level: `schema id name aliases description group enabled legacy
origin_host managed_by revision created updated template`. Tables: `[profile] hermes`,
`[model] preset base_url`, `[sandbox] enabled`, `[desktop] enabled autostart vnc cdp resolution`,
`[matrix] enabled mxid`, `[ui] color shape character picture_aliases`, `[mood] enabled`.
Unknown keys are preserved on rewrite.

The registry holds **intent and identity only**. Live state (access mode, desktop up/down) is read from
the helpers at run time; secrets stay in each profile's `.env` and are never copied into the registry.

## 4. Commands (exact steps and rollback)

Global flags: `--dry-run` (print, change nothing), `--yes`. Exit codes: 0 ok, 1 failed (rolled back),
2 usage, 3 refused (called from inside a bot), 4 not available yet.
Mutating commands refuse to run from a bot's own tool process.

| Command | Steps | Rollback |
|---|---|---|
| `create NAME [--group G] [--from BOT\|--no-template] [--matrix\|--no-matrix] [--start-desktop] [--soul FILE] [--id ID]` | validate name/id; allocate a free vnc/cdp pair (registry + live listeners); write registry; `hermes profile create <id> --no-alias [--clone-from T]`; fresh `SOUL.md`/`USER.md`/`MEMORY.md` from templates; set `terminal.command_wrapper`, `terminal.cwd`, `browser.cdp_url`, enable the sandbox plugin; create sandbox dirs; create pictures dir; optional desktop start and Matrix step; refresh bars | on any failure the completed steps are undone in reverse (registry removed, new profile moved to the archive, empty sandbox dirs removed) |
| `provision BOT` | same as create's profile/sandbox/config steps for an existing entry (e.g. after `import`) | idempotent |
| `delete BOT [--purge]` | refuse while the bot's Hermes process runs; revoke full access; stop desktop; **move** registry entry, profile, sandbox, desktop dirs and access state into `archive/<id>-<ts>/` with a `MANIFEST.tsv`; `--purge` needs the id typed back and then removes the archive | `bot restore ARCHIVE` moves everything back (refuses if any target exists) |
| `rename BOT NEW` | registry `name`, old name to `aliases`, profile UI title (backup first) | edit back / backup file |
| `edit BOT soul\|user\|memory\|config\|profile\|registry` | timestamped backup, `$VISUAL`/`$EDITOR`, backup dropped if unchanged | backup file |
| `skills BOT list\|add DIR\|rm SKILL\|edit SKILL\|hermes ...` | `rm` moves the skill into the archive | move back |
| `group list\|set\|rename`, `enable\|disable` | registry only (disable also revokes full access and stops the desktop) | flip back |
| `sandbox BOT status\|lock\|unlock [--for DUR]\|toggle\|ensure\|reset` | delegates access changes to the access helper; `reset` archives the sandbox home | restore from archive |
| `desktop BOT start\|stop\|restart\|status\|view\|ports` | delegates to the desktop helper with the registry ports | stop |
| `matrix status\|add BOT [--create]\|off BOT` | `add` runs the Matrix login helper interactively (it prompts for the password; bot-cli never sees it), then marks the registry | `off` |
| `doctor [BOT]`, `apply [BOT]`, `orphans [list\|archive P]` | drift checks / re-apply registry to profile config / archive unregistered profiles (move) | backups / `restore` |
| `migrate [--dry-run\|--write]` | adopt existing Hermes profiles that have a `config.yaml` (legacy ids) | delete the written entries |
| `export`, `import` | section 7 | import keeps a backup of each replaced entry |

Every file edit: copy to `<file>.bak-botcli-<UTC>` with the same mode, write to a temp file in the same
directory, `mv` over the original, keep the original mode. Each mutating command appends one line to
`~/.local/state/bot-cli/history.log`.

## 5. Front-ends read the registry

* Waybar: one `custom/bots` module (`bot waybar`, signal 15): lock icon when all bots are sandboxed,
  open lock plus names and remaining time when one has full access, monitor icon plus count of running
  desktops; empty (hidden) on a host without bots. Click: `bot menu`; right-click: `bot lock-all`.
* Menus: `bot rows` gives one summary row and a row per bot with full access; `bot menu` is a bemenu
  picker with per-bot actions.
* Service panels: `bot services` gives one desktop row per bot (`hide_down=yes`, so rows show only while
  a desktop runs).
* Sandbox library / wrappers: accept exactly the registered ids; an unreadable entry fails closed.
* Desktop helper: bots and ports from `bot list --ids --with desktop` and `bot ports <id>`.

## 6. Defaults

* Sandbox and desktop: on for every bot. Desktop autostart: off for new bots (on for adopted ones that
  were already started at login).
* Matrix: off unless `--matrix` or `bot matrix add`.
* Template: `host.toml template_bot` (config and skills are cloned; identity files are always fresh).

## 7. Central management and sync interface

Goal: a separate management service (for example a VM that later also hosts the sandboxes) owns the
data and keeps a copy on each endpoint. bot-cli stays the endpoint agent.

* **Unit of sync**: one registry entry (`<id>.toml`). Ids are globally unique (random), so entries from
  many hosts never collide.
* **Versioning**: `revision` (integer, bumped on every local write) and `updated` (UTC). `managed_by`
  says who owns the entry (`local` or a manager id); `origin_host` records where it was created.
* **Export** (`bot export [BOT...] [--out DIR]`): `DIR/manifest.toml` (`format = "bot-cli-export"`,
  `schema`, `version`, `host`, `exported_at`, `count`, `[sha256] <id> = <hash>`) plus `DIR/bots/<id>.toml`.
  Registry only: no profiles, memories, sandboxes or credentials.
* **Import** (`bot import DIR [--dry-run] [--replace] [--provision]`): verifies format, schema and every
  checksum; adds new entries; updates an existing entry only when the incoming `revision` is higher
  (or `--replace`); backs up what it replaces; `--provision` builds the profile/sandbox/config for new
  entries. Rejected entries are reported, never half-applied.
* **Pull model (planned)**: `host.toml [sync] manager = "<url>"`, `bot sync pull` fetches an export
  bundle and runs `import`; `bot sync push` uploads `export`. Conflict rule: the manager wins for
  entries with `managed_by = <manager>`; local wins for `managed_by = local` until the owner hands an
  entry over (`bot edit <id> registry`).
* **Data that never syncs through the registry**: `.env` secrets, Matrix tokens, memories, sessions,
  sandbox contents. Moving a whole bot between hosts uses `bot delete` (archive) + copying the archive
  + `bot restore` (a future `bot move` can wrap this), so the archive format is the bulk-transfer unit.

## 8. Install, upgrade, deploy

* Public repo, no secrets, hostnames, addresses or personal names. Real host config stays in
  `~/.config/bots/host.toml`, examples in `examples/`.
* `install.sh --check` (dependency report), `install.sh` (copy to `~/.local/share/bot-cli`, link
  `~/.local/bin/bot`, write a manifest, create `host.toml` only if missing, never overwrite foreign
  files), `--upgrade` (`git pull --ff-only` when the checkout is a git clone, then reinstall),
  `--uninstall` (manifest files only), `--dry-run`.
* Missing packages are reported, not installed: on Guix the owner installs them.
* Tests: `tests/run.sh` builds a fake home with stub helpers and exercises migrate, create (with
  rollback), rename, group, enable/disable, export/import, delete/restore and the bar output.

## 9. Later phases

* herdr: one workspace per group and one tab per bot (`bot herdr sync`), portrait plugin from the
  registry.
* Autostart: a login hook that starts `desktop.autostart` desktops (replacing fixed lists).
* Matrix helpers and room config from the registry, so new ids can join.
* Mood and portrait scripts from the registry (persona table per bot).
* `bot migrate-ids --apply`, `bot sync pull|push`, `bot move`.
* Per-bot browser-activity indicator inside `bot waybar`.
