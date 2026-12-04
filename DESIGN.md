# bot-cli design

Status: v0.6 (backup/restore .tgz, delete confirmation; endpoints and roles in 0.5.x). This document is generic; host-specific notes live outside the repo.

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
| `create NAME [--role R] [--personality P] [--presence X] [--template T\|--from BOT\|--no-template] [--group G] [--avatar FILE] [--matrix] [--start-desktop] [--honcho|--no-honcho] [--voice V|--no-voice] [--vision|--no-vision] [--soul FILE] [--id ID]` | validate name/id/library entries; allocate a free vnc/cdp pair (registry + live listeners); write registry; `hermes profile create <id> --no-alias` (never `--clone-from`); render the template's `config.yaml`/`profile.yaml` (Hermes' own defaults kept as `*.hermes-default`, its `_config_version` carried over) or, with `--from`, copy only `config.yaml` + `skills/`; compose `SOUL.md` from role + personality + presence; `USER.md`/`MEMORY.md` starters; `.env.example` and an empty `.env` (600); set `terminal.command_wrapper`, `terminal.cwd`, `browser.cdp_url`, enable the sandbox plugin; create sandbox dirs; generic avatar + mood images; optional custom avatar, desktop start and Matrix step; refresh bars | on any failure the completed steps are undone in reverse (registry removed, new profile moved to the archive, empty sandbox dirs removed) |
| `provision BOT` | same as create's profile/sandbox/config steps for an existing entry (e.g. after `import`) | idempotent |
| `delete BOT [--yes] [--backup]` | refuse while Hermes is running; type the **name**, then `[b]ackup-then-delete` / `[d]elete` / `[c]ancel`. Removes registry, profile, sandbox, pictures, launchers, desktop/access state, and matching menu snippets. Legacy bots need `--force-legacy` and still require the typed name. Honcho workspace data is optional. | `bot backup` first, then `bot restore ARCHIVE.tgz` |
| `rename BOT NEW` | registry `name`, old name to `aliases`, profile UI title (backup first) | edit back / backup file |
| `edit BOT soul\|user\|memory\|config\|profile\|registry` | timestamped backup, `$VISUAL`/`$EDITOR`, backup dropped if unchanged | backup file |
| `skills BOT list\|add DIR\|rm SKILL\|edit SKILL\|hermes ...` | `rm` moves the skill into the archive | move back |
| `group list\|set\|rename`, `enable\|disable` | registry only (disable also revokes full access and stops the desktop) | flip back |
| `sandbox BOT status\|lock\|unlock [--for DUR]\|toggle\|ensure\|reset` | delegates access changes to the access helper; `reset` archives the sandbox home | restore from archive |
| `desktop BOT start\|stop\|restart\|status\|view\|ports\|autostart [on\|off]` | delegates to the desktop helper with the registry ports; `autostart` flips `desktop.autostart` (registry only) | stop / flip back |
| `mood BOT [on\|off\|status]` | flips `mood.enabled` (registry only); mood tools give such a bot the generic SFW vocabulary | flip back |
| `herdr status\|sync [--group G] [--run]` | reads `herdr workspace list` / `tab list`; per group finds a workspace labelled with the group (`default` -> `bots`), creates it if a tab is needed (`--no-focus`), then one tab per enabled bot labelled with its display name (`--env BOT_ID=<id>`); a bot whose label already exists in any workspace is kept there; `--run` sends `hermes -p <id>` to the new tab's pane. Never closes or renames existing workspaces/tabs, never starts or stops the herdr server | close the new tabs in herdr |
| `matrix status\|add BOT [--create]\|off BOT` | `add` runs the Matrix login helper interactively (it prompts for the password; bot-cli never sees it), then marks the registry | `off` |
| `library list\|show`, `template list\|show\|init` | read the library / copy the built-in template to `~/.config/bots/templates/hermes/NAME` | delete the copy |
| `avatar show\|set\|reset [--moods]\|init\|sync BOT` | place images in the picture folder and the Hermes `assets/`; a replaced non-generic image is kept as `*.bak-botcli-<ts>`; generic images (known by checksum) are simply replaced | backups |
| `appearance BOT --prompt\|--example [--moods] [--set-avatar]` | local backend only; SFW prompt check + single-subject suffix (solo, one person only, head-and-shoulders) and negative prompt (twins, groups, split images, collages); writes new `<id>_sdlocal_*` files; mood images replace only generic ones (others go to `moods/_sdlocal/<ts>/`) | delete the new files |
| `matrix avatar BOT [FILE]` | only from the owner's terminal: `bot-matrix-avatar` reads the three `MATRIX_*` keys from that bot's `.env`, uploads, sets `avatar_url`; never prints the token | set another avatar |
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
* Start-up script: desktops from `bot list --tsv --with autostart` (column 1 id, column 8 cdp port).
  `migrate` sets `autostart = true` for adopted bots that had a desktop; `create` sets `false`.
* Mood / portrait tools: every registry id is a character; bots with `mood.enabled = true` get the
  generic SFW vocabulary (the twelve words in `library/appearance/moods.tsv`, each with a generic image),
  baseline picked from `persona.personality`. Hand-tuned characters keep their own tables.
  Generic images are known by checksum (`avatars/generic/SHA256SUMS`): for a registry bot, a mood image
  that is still generic yields to the bot's custom portrait/avatar (Hermes `assets/portrait.jpg`, then the
  picture folder's avatar), so a new avatar shows everywhere before matching mood images exist; real
  mood images always win. `bot avatar set` and `bot doctor` point at `bot appearance BOT --moods`.
* Terminal multiplexer: `bot herdr sync` (see the table above). Portrait/status plugins detect a bot by
  its id in the pane's command line or by its display name / aliases in the tab label.
* Window rules: match the window class pattern `<prefix>.hermes.[a-z0-9][a-z0-9_-]*` instead of naming
  bots, so new ids need no compositor edit.
* Python tools: `integrations/botreg.py` (stdlib, read-only, never raises; `REG_DIR` can be pinned for
  daemons). A tool that falls back to a fixed list when bot-cli is missing should treat a present but
  empty registry as "no bots", not as "use the fixed list".

## 6. Defaults

* Sandbox and desktop: on for every bot. Desktop autostart: off for new bots (on for adopted ones that
  were already started at login).
* Matrix: off unless `--matrix` or `bot matrix add`.
* Template: the built-in clean Hermes template (`template_bot = "builtin"`, or `"builtin:NAME"` for a
  local copy). Cloning another bot is opt-in with `--from` and copies only `config.yaml` + `skills/`.
  A `template_bot` that names a bot (the v0.1 behaviour) is ignored with a warning.
* Persona: role `assistant`, personality `warm`, presence `neutral` unless given.
* Avatar: the generic set for the bot's presence until `bot avatar set` or `bot appearance --set-avatar`.

## 6a. Templates, library, avatars, appearance

* Template dir: `config.yaml.tmpl`, `profile.yaml.tmpl`, `SOUL.md.tmpl`, `USER.md.tmpl`, `MEMORY.md.tmpl`,
  `.env.example` (keys only), `skills/`, `TEMPLATE.toml`. Placeholders: `{{NAME}} {{ID}} {{NAME_Q}}
  {{DESCRIPTION_Q}} {{COLOR_Q}} {{SHAPE}} {{MODEL_BASE_URL}} {{MODEL_NAME}} {{CONTEXT_LENGTH}} {{WRAPPER}}
  {{CWD}} {{CDP_URL}} {{IMAGE_BASE_URL}} {{IMAGE_MODEL}} {{ROLE}} {{PERSONALITY}} {{PRESENCE}} {{PRONOUNS}}`.
  Values come from `host.toml [model]`, `[image]`, the registry entry and the library.
* Library entry: Markdown with a small front matter (`title`, `summary`; presence adds `pronouns`,
  `avatar`, `appearance`). Search order: `~/.config/bots/library` then the built-in `library/`. This
  is the shape a future shared repository of roles/personalities/appearances will use.
* Registry keys added: `template`, `[persona] role personality presence`, `ui.avatar`
  (`generic:<presence>` | `custom`), `ui.appearance_prompt`, `ui.appearance_seed`.
* Image backend discovery: `host.toml [image] url` → the first registered bot's
  `image_gen.openai.base_url` → `http://127.0.0.1:7860/v1`. Kinds: `openai` (POST
  `/images/generations`, negative prompt and seed passed in an `<sd_cpp_extra_args>` block) and
  `comfyui` (POST `/prompt` with the owner's workflow file, poll `/history`, fetch `/view`).
  bot-cli never starts, stops or restarts a backend.

### What syncs where

| Target | v0.2 | Later |
|---|---|---|
| Picture folder `~/Pictures/<character>/avatar.*`, `moods/<mood>.png` | written by `create`, `avatar`, `appearance` | |
| Hermes `assets/avatar.png`, `assets/portrait.jpg` | written (a converter such as ImageMagick fills the other format when present) | |
| Portrait/mood scripts | read the same folder layout; registry ids can be added to their bot list | per-bot mood vocabularies from the library |
| Matrix avatar and display name | `bot matrix avatar` (owner runs it); display name via the login helper | pushed by the central manager |
| Central manager | registry keys travel with export/import; images do not | image bundles in the archive/export format |

## 6b. Roles, skills, display names, legacy bots (0.4)

* **Skill sets.** `TEMPLATE.toml` has `skills` (baseline) and `toolsets` (must stay on);
  `library/roles/<role>.toml` has `skills`. Wanted set = baseline ∪ role. Creation uses
  `hermes profile create --no-skills` (Hermes writes `.no-bundled-skills`, so `hermes update` seeds
  only its essential `hermes-agent` and never re-adds the others), then
  `hermes -p ID skills install NAME --yes` per skill: Hermes copies the bundled or official copy and
  records it in `.bundled_manifest`, so updates keep refreshing it. Removal moves the skill folder to
  `archive/skills/` (Hermes treats a tracked skill that is gone as user-deleted and leaves it gone).
  `--prune` only archives Hermes-bundled copies; learned, hub and local skills are never pruned.
* **Skills on demand.** Bots cannot run `bot` (agent guard) and their shell is sandboxed, so
  installing is the owner's step: the SOUL/AGENTS rule makes the bot ask, the owner runs
  `bot skills BOT add SKILL` (or `hermes -p ID skills install`).
* **Display names.** Hermes reads `profile.yaml display_name` (presentation only: `hermes profile
  list/show`, desktop app, rooms). The CLI/TUI prompt prefix (`bot-45d31f ❯`) and the banner's
  `Profile:` line always print the canonical profile id; Hermes has no setting for them. bot-cli
  therefore also writes a skin (`branding.agent_name`, `response_label`, `welcome`, `banner_logo`)
  and a launcher alias via `hermes profile alias ID --name NAME`. Renaming the profile id itself is
  out (ids are opaque and permanent).
* **Legacy.** `legacy = true` or `template = "legacy"` means "never rewrite": guarded commands call
  `legacy_guard` and stop unless `--force-legacy`. Manifests: `sha256  ./path` per file, `link` lines
  for symlinks, sections per folder, in `~/.local/state/bot-cli/manifests/` (mode 600). Excluded:
  `state.db*`, `projects.db*`, `*.lock`, `logs/ cache/ audio_cache/ image_cache/ sessions/
  terminal-sessions/ runtime/ telemetry/ state/ plugin-update-checks/ source-checks/
  pending_messages/ cron/output/`, `processes.json`, model caches, `.hermes_history`,
  `.skills_prompt_snapshot.json`, `cron/ticker_*` (cron heartbeat), `channel_directory.json`, `mood.json` (live mood), `auth.json`
  (token refreshes), `skills/.usage.json`, `skills/.curator_state`.
* **Bundles.** `#bot-cli-bundle 1 KIND NAME`, then `@file MODE PATH` + base64 + `@end` per file;
  paths must be relative without `..`. Plain text so hosts without tar/gzip/python can use it.

## 6c. Features and create defaults (0.5)

Registry keys `features.honcho` (bool), `features.voice` (Kokoro voice name, empty = off), `features.vision` (bool).
A key that is absent means "not managed": bot-cli never touches that part of the config (older bots, clones, legacy).
`feat_apply` edits only whole top-level blocks of the profile `config.yaml` (`memory.provider`, `tts`, `voice`, `stt`,
`auxiliary.vision`), each edit atomic with a timestamped backup; `honcho.json` is created only when missing
(workspace = aiPeer = id, peerName = host `[honcho] user_peer`), never removed (turning Honcho off just unsets the provider).
Values mirror the legacy bots' configs (read as reference only; `.env` never read).
`pick KEY CLI TEMPLATE_DIR` resolves create options: CLI > `defaults.toml` (> host.toml `[defaults]`) > `TEMPLATE.toml`
(`[features]` too) > built-ins (model_base_url falls back to host.toml `[model]`). `bot defaults set` validates keys,
library names and booleans and writes `defaults.toml` mode 600 with a backup.

## 6d. Additional built-in roles (0.5.1)

Built-in roles live in `library/roles/<id>.md` (SOUL/AGENTS blurb: `title`, `summary`, body) plus
`<id>.toml` (`name`, `skills` on top of the template baseline). 0.5.1 adds:

| id | title | skills (bundled Hermes names) |
|---|---|---|
| pentester | Penetration Tester | codebase-inspection, systematic-debugging, requesting-code-review, github |
| forensic-analyst | Forensic Analyst | codebase-inspection, systematic-debugging, pdf, docx, xlsx, grounded-citations |
| vciso-compliance | vCISO, Compliance Auditor | pdf, docx, powerpoint, grounded-citations, weekly-review-planning, document-to-action-items |
| qa-doc-editor | QA Analyst, Doc Editor | dogfood, test-driven-development, requesting-code-review, humanizer, docx, pdf |
| software-engineer | Software Engineer | codebase-inspection, github, systematic-debugging, test-driven-development, requesting-code-review, simplify-code |

These ship in the app library. A host install copies them with the rest of `library/`; they are not
host-local `~/.config/bots/library` roles. Specialized optional skills (for example official security
skills) stay on demand: the bot asks, the owner runs `bot skills BOT add SKILL`.

## 6e. Model endpoints and llm-router (0.5.1)

Built-in URLs for new bots (overridable per module; precedence CLI `--endpoint` / `bot endpoints set`
> `defaults.toml` (`endpoint_chat`, `endpoint_vision`, … or `[endpoints.chat]`) > template
`[endpoints.chat]` > `host.toml` `[model]`/`[vision]`/`[voice]`/`[image]`/`[reasoning]`/`[embeddings]`
> built-in):

| module | Hermes keys | built-in URL | built-in model |
|---|---|---|---|
| chat | `model.base_url` / `model.default` | `http://127.0.0.1:8095/v1` (llm-router) | local |
| reasoning | registry `endpoints.reasoning` (router classifies task traffic on the chat URL) | same as chat | local |
| vision | `auxiliary.vision.base_url` / `model` (when the vision feature is on) | same router | local |
| embeddings | registry `endpoints.embeddings` | same as chat | local |
| voice | `tts.openai.base_url` / `model` (when voice is on) | `http://127.0.0.1:8880/v1` | kokoro |
| hearing | STT remains the whisper command; URL recorded for show/set | `http://127.0.0.1:8092/v1` | whisper |
| image | `image_gen` + `providers.local-images` | `http://127.0.0.1:7860/v1` (sd-server; ComfyUI via `[image] kind`) | default |

`bot endpoints BOT [show]`, `bot endpoints BOT set MODULE URL[,model=NAME]`. Legacy bots are
read-only. `model_base_url` remains an alias for the chat URL. Code default for `[model] base_url`
is the router, not `:8080`.

## 6f. Full bot backup and restore (0.6.0)

* **Archive format**: gzip-compressed ustar (`.tgz`, mode 600) with `MANIFEST.toml` (`format = "bot-cli-backup"`, schema, bot-cli version, `bot_id`, `bot_name`, `host`, `created_at`, honcho approach) and `FILES.tsv` (relative path, mode, type, sha256). Default directory: `~/bot-backups/` (`<id>-<name>-<timestamp>.tgz`). System `tar`+`gzip` are used when present; otherwise bot-cli writes a valid stored-deflate `.tgz` so hosts without those tools can still backup.
* **Contents**: Hermes profile (including `.env`, never printed), sandbox, pictures (`ui.character` and aliases), desktop config/share/state, access state, launchers that reference this profile id, optional herdr/niri/llm-panel/lounge snippets for this id only, and Honcho data.
* **Honcho**: investigated deployments use one shared API (`127.0.0.1:8000`) and one shared Postgres (plus Redis). Backup **must not** `pg_dump` the whole database (it holds every workspace). Export walks the v3 API (`/v3/workspaces/list`, then peers, sessions, messages, conclusions) and keeps only the workspace named in `honcho.json` (or the bot id). Restore creates that workspace/peers/sessions/messages via the same API. If the API is down, the rest of the archive still proceeds and Honcho is skipped with a warning.
* **Restore**: verifies checksums; refuses an existing id unless `--force` (existing bot is backed up first) or `--as NEWNAME` (new opaque id). Re-registers, copies files, rewrites launchers, refreshes bar feeds. Does not start or restart Hermes, herdr, llama-local, ComfyUI, or the Matrix gateway. `bot herdr sync` can recreate tabs later. Older directory archives from pre-0.6 `bot delete` (`MANIFEST.tsv`) still restore.
* **`bot export BOT -o FILE.tgz` / `bot import FILE.tgz`**: aliases of backup/restore. `bot export --out DIR` remains the registry-only sync bundle (section 7).
* **Tests**: round-trip backup → delete → restore on a throwaway bot in a temporary `HOME`; checksum mismatch is rejected; `--as` allocates a new id; legacy delete is refused.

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
  rollback), rename, group, enable/disable, export/import, backup/restore `.tgz`, delete confirmation and the bar output.

## 9. Later phases

* herdr: one workspace per group and one tab per bot (`bot herdr sync`), portrait plugin from the
  registry.
* Autostart: a login hook that starts `desktop.autostart` desktops (replacing fixed lists).
* Matrix helpers and room config from the registry, so new ids can join.
* Mood and portrait scripts from the registry (persona table per bot).
* `bot migrate-ids --apply`, `bot sync pull|push`, `bot move`.
* A shared library repository (roles, personalities, presences, appearance presets) pulled into
  `~/.config/bots/library`; per-presence/per-role generic avatar variants; per-bot mood vocabularies.
* Per-bot browser-activity indicator inside `bot waybar`.
