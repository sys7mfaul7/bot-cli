# bot-cli

`bot` is a small command line tool for running several local Hermes
agent profiles ("bots") on one machine, in the spirit of a bot-management app: each bot gets its own
profile, a private sandbox, a headless desktop with a browser, an optional Matrix account, a group, and
menu/bar entries, all driven from one local registry.

* Pure bash + coreutils + awk/sed. No Python needed for `bot` itself.
* One file per bot in `~/.config/bots/bots.d/<id>.toml`; host settings in `~/.config/bots/host.toml`.
* Bots get an **opaque, permanent id** (`bot-3f9a1c`). The name is a display field, so renaming never
  moves a directory.
* `bot backup BOT` writes a mode-600 `.tgz` under `~/bot-backups/` (Hermes profile including `.env`, sandbox, pictures, launchers, desktop/access state, and this bot's Honcho workspace via the API). `bot delete` asks you to type the bot name, then `[b]ackup-then-delete` / `[d]elete` / `[c]ancel`. Legacy bots cannot be deleted without `--force-legacy` (the name is still required); `bot backup` works on them read-only.
* Never reads or prints credentials. Steps that need a password (Matrix) prompt you in your own terminal.

## Install

```sh
git clone https://github.com/sys7mfaul7/bot-cli ~/src/bot-cli
~/src/bot-cli/install.sh --check     # dependency report, changes nothing
~/src/bot-cli/install.sh             # installs to ~/.local/share/bot-cli, links ~/.local/bin/bot
bot migrate --dry-run                # shows registry entries for Hermes profiles that already exist
bot migrate --write                  # writes them
bot doctor
```

Upgrade: `~/src/bot-cli/install.sh --upgrade` (fast-forward `git pull`, then reinstall; idempotent).
Uninstall: `install.sh --uninstall` (removes code only; registry, archives and state stay).

## Everyday use

```sh
bot list                              # id, name, group, access, desktop, ports, matrix
bot create "Ada" --group lab          # new id, clean Hermes profile from the built-in template, sandbox,
                                      # desktop ports, generic avatar + mood images, menu + bar entries
bot create "Ada" --role technician --personality direct --presence feminine
bot create "Ada" --from bot-0a0a0a    # opt-in: copy config.yaml + skills from another bot (never its .env)
bot create "Ada" --matrix             # also run the Matrix login helper (prompts for the password)
bot library list                      # roles, personalities, presence, example portraits, templates
bot appearance ada --example 2 --moods --set-avatar   # portrait + mood images on the LOCAL image backend
bot avatar set ada ~/face.png | bot avatar reset ada [--moods] | bot avatar show ada
bot edit ada soul|user|memory|config|profile|registry
bot skills ada list | add DIR | rm SKILL | edit SKILL
bot rename ada "Ada Lovelace"         # display name only; old name kept as an alias
bot group set ada research
bot sandbox ada status|unlock --for 30m|lock|reset
bot desktop ada start|view|stop|status
bot desktop ada autostart on|off      # start this desktop from your "bring everything up" script
bot mood ada on|off                   # generic SFW mood system (12 words with generic portraits)
bot herdr status                      # plan: one herdr workspace per group, one tab per bot
bot herdr sync [--group G] [--run]    # create what is missing (never closes anything); --run starts `hermes -p <id>`
bot disable ada | bot enable ada
bot backup ada                        # ~/bot-backups/bot-XXXXXX-ada-<ts>.tgz (or -o PATH)
bot restore ~/bot-backups/bot-XXXXXX-ada-<ts>.tgz
bot restore archive.tgz --as Ada2    # new id on collision; --force replaces after backing up the existing bot
bot delete ada                        # type the name, then [b]ackup-then-delete / [d]elete / [c]ancel
bot delete ada --yes --backup         # non-interactive backup then delete
bot menu                              # bemenu picker: chat, desktop, access, edit, skills, rename, group
```

## Templates, library and avatars

* **Built-in Hermes template** (`templates/hermes/default/`): boilerplate `config.yaml` and `profile.yaml`
  (model URL, sandbox wrapper, desktop CDP port and local image backend filled in from `host.toml` at
  create time), clean `SOUL.md` / `USER.md` / `MEMORY.md` starters, an empty `skills/` and a key-only
  `.env.example`. `bot template init mine` copies it to `~/.config/bots/templates/hermes/mine` for
  your own clean files; select it with `--template mine` or `template_bot = "builtin:mine"`.
  Cloning another bot is opt-in (`--from`) and never copies `.env`, memories or sessions.
* **Library** (`library/`): `roles/`, `personalities/`, `presence/` (feminine, masculine, neutral) and
  `appearance/examples/`. `bot create --role R --personality P --presence X` composes them into
  SOUL.md. Entries in `~/.config/bots/library/<kind>/` add to or override the built-in ones.
* **Generic avatars** (`avatars/generic/<presence>/`): simple SFW silhouettes drawn by
  `tools/gen-avatars.py` (an avatar, a portrait and one image per mood). Every new bot gets them
  until you replace them; bot-cli recognises its own generic images by checksum and never overwrites
  an image you made.
* **Appearance** (`bot appearance`): generates a portrait (and with `--moods` one image per mood) on
  the **local** image backend only: an OpenAI-style `/v1/images/generations` server such as
  stable-diffusion.cpp's sd-server, or ComfyUI with a workflow file. Non-local URLs are refused, prompts
  are kept safe for work, and if the backend is down bot-cli prints how to start it and exits.
  Every portrait prompt asks for a single subject (solo, one person only, head-and-shoulders)
  and the negative prompt rejects twins, groups, split images and collages. Images are saved as
  `<id>_sdlocal_<date>_<time>_<hex>.png` in the bot's picture folder.

| Where the avatar goes | Now | Later |
|---|---|---|
| `~/Pictures/<id>/avatar.*` and `moods/<mood>.png` | yes (`bot avatar`, `bot appearance`) | |
| Hermes profile `assets/avatar.png`, `assets/portrait.jpg` | yes | |
| mood/portrait scripts that read `~/Pictures/<id>/moods` | yes, via the folder layout | per-bot mood tables |
| Matrix avatar | `bot matrix avatar BOT` (you run it; uses the bot's own token) | central manager |

## Roles, skills, templates and legacy bots (0.4)

* **Minimal skills.** A new bot is created with `hermes profile create --no-skills` and then gets only
  its template's baseline (`TEMPLATE.toml skills`: `hermes-agent`, `computer-use`,
  `blocked-page-recovery`) plus its role's list (`library/roles/<role>.toml`), not every bundled
  skill. Apple-only skills are not in any baseline. Change single skills any time:
  `bot skills BOT add|remove SKILL...` (Hermes bundled names, `official/CATEGORY/NAME` for optional
  ones, or a folder with `SKILL.md`); `bot skills BOT diff` / `sync [--prune]` compare with the
  template + role set; `bot skills catalog [TEXT]` lists what Hermes ships.
* **Baseline tools.** Every template keeps web search, the desktop browser, terminal and file tools,
  computer use and skills on (`platform_toolsets: cli: [hermes-cli]`; `bot doctor` warns if one is
  disabled). SOUL.md and the workspace `AGENTS.md` carry the rule for skills on demand: the bot names
  the skill and asks first; after a yes the owner runs `bot skills BOT add SKILL`.
* **Roles.** Built-in: `assistant`, `companion`, `researcher`, `technician`, `tutor`, `writer`, plus `pentester` (Penetration Tester), `forensic-analyst`, `vciso-compliance` (vCISO, Compliance Auditor), `qa-doc-editor` (QA Analyst, Doc Editor) and `software-engineer`. `bot role list|show|create|export|import`: `create ops --from technician --add pdf
  --remove github`, skill names are checked against the local Hermes install. A role travels as one
  Markdown file (`bot role export R --out r.role.md`).
* **Templates.** `bot template list|show|create|export|import|apply`: `create NAME --from-bot BOT`
  turns a bot into a template (placeholders for ids/ports, its skill list; never `.env`, memories or
  sessions); `export` writes a portable text bundle (no tar needed; `.tar.gz` when `tar` exists);
  `apply BOT --template T --role R [--prune]` rebases a bot (try it with `--dry-run`).
* **Finishing.** `bot create NAME --template T --role R` on a bot that already exists checks what is
  missing (profile, skills, Hermes label, sandbox, generic images) and fills only that in.
* **Names in Hermes.** `create`, `rename` and `provision` set `profile.yaml display_name`, a small
  bot-cli skin (`skins/<id>.yaml`: banner, reply label and agent name show the name; `display.skin`)
  and a launcher alias (`ada` runs `hermes -p bot-xxxxxx`); `bot label BOT` re-applies them. herdr tabs
  use the name already. Hermes always prints the profile id in the prompt prefix and the banner's
  `Profile:` line; it has no setting for those.
* **Legacy bots.** `bot adopt oldbot --role companion` registers a bot without touching a single file:
  `legacy = true`, `adopted = true`, `template = "legacy"` (the role is informational). It writes
  sha256 manifests of the profile and picture folders before and after (volatile state such as
  `state.db`, logs, caches and sessions excluded; `.env` is hashed, never read out) and reports
  "byte-for-byte unchanged". Template apply, skills sync, avatar set/reset/init/sync, appearance and
  mood refuse legacy bots unless `--force-legacy` is given; `bot apply` and `bot rename` only touch
  their registry entry. `bot skills BOT add|remove` changes just the named skill.
  `bot manifest BOT [--out F]` / `bot manifest verify BOT F` re-check any time.

## Memory, voice, vision and defaults (0.5)

New bots are wired to the host's local services the way the older bots are:

* **Honcho memory**: `memory.provider: honcho` plus a per-bot `honcho.json` (mode 600) whose workspace,
  AI peer and host entry are the bot id. Your own peer name comes from `host.toml [honcho] user_peer`.
  No keys are written; a local Honcho needs none.
* **Voice**: Kokoro TTS (`[voice] tts_url`, default `:8880`) with a voice picked by presence or set
  explicitly, plus whisper speech-to-text when `~/.local/bin/whisper-stt` exists.
* **Vision**: `auxiliary.vision` (default: llm-router `:8095`; override with `[vision]`, `--endpoint vision=...`, or a dedicated VL server on `:8091`).

Toggle per bot with `bot create NAME --honcho|--no-honcho --voice VOICE|--no-voice --vision|--no-vision`,
later with `bot features BOT [same flags]` (config backed up first; legacy bots are refused).
Bots created before 0.5 are left alone until you run `bot features` on them.

Defaults for `bot create` live in `~/.config/bots/defaults.toml` (or a `[defaults]` section in `host.toml`;
see `examples/defaults.toml.example`): template, role, personality, presence, group, honcho, voice,
kokoro_voice, vision, autostart, mood, matrix, model_base_url. Precedence: CLI flag > defaults file >
template `TEMPLATE.toml` > built-ins.

```
bot defaults show            # every key, its value and where it came from
bot defaults set role technician
bot defaults set kokoro_voice af_bella
bot defaults edit
```

## Extra built-in roles (0.5.1)

Five more library roles, each with a small skill list on top of the template baseline (browser, computer
use, terminal, files, and the skills-on-demand rule). Skill names are Hermes bundled skills.

## Endpoints (0.5.1)

New bots point their **model** endpoints at the local llm-router, `http://127.0.0.1:8095/v1`
(chat, reasoning, vision, embeddings; model `local`). Voice stays Kokoro on `:8880`, hearing/STT on
the whisper command (`:8092` when that server is up), and image gen on sd-server/ComfyUI (`:7860` by
default). Each module can be overridden, with the same precedence as other create defaults:
CLI > `defaults.toml` > template > `host.toml` > built-in.

```
bot create "Ada" --endpoint vision=http://127.0.0.1:8091/v1,model=qwen3-vl-8b
bot defaults set endpoint_image http://127.0.0.1:8188
bot endpoints ada show
bot endpoints ada set voice http://127.0.0.1:8880/v1,model=kokoro
```

`bot endpoints set` is refused on legacy bots. Existing non-legacy bots are left alone until you run
it (or `bot create` finishing + `--endpoint`). `model_base_url` is still accepted as an alias for
the chat URL.

## Backup and delete (0.6.0)

* `bot backup BOT [-o PATH]` writes a gzip-compressed archive (mode 600) under `~/bot-backups/` by default, named `<id>-<name>-<timestamp>.tgz`. The archive has `MANIFEST.toml` (format, schema, bot-cli version, bot id, host, time) and `FILES.tsv` (relative path, mode, type, sha256). Restore verifies checksums before writing anything back.
* Included: the Hermes profile directory (`.env` as-is, mode 600, never printed), sandbox (`~/bots/<id>`), `~/Pictures/<id>` (and character aliases), desktop/VNC/CDP dirs and access state, launcher wrappers in `~/.local/bin` that point at this profile, matching llm-panel/lounge snippets, a herdr tab snapshot if herdr is already running, and Honcho data for **this workspace only** (v3 API; the Honcho service uses one shared Postgres — a full `pg_dump` is never taken).
* `bot restore ARCHIVE [--as NEWNAME] [--force]` re-registers the bot, restores files and launchers, refreshes waybar/llm-panel feeds, and re-imports the Honcho workspace. It does not start Hermes, herdr, or the Matrix gateway. An older `bot delete` directory archive (`MANIFEST.tsv`) still restores.
* `bot delete BOT` requires the display name typed back, then `[b]` / `[d]` / `[c]`. `--yes --backup` is the non-interactive path. Honcho workspace deletion is optional (`--honcho-data` / `--no-honcho-data`; default is to leave it). Legacy bots (template `legacy`) are refused unless `--force-legacy` and the name is still typed.

## Front-ends

* `bot waybar` - JSON for one Waybar custom module (all bots, no per-bot config). See `integrations/`.
* `bot rows` / `bot services` - lines for dmenu/bemenu-style panels.
* `bot list --json|--tsv|--ids [--with sandbox|desktop|matrix|mood|autostart]` - for anything else
  (a start-up script starts `bot list --ids --with autostart` desktops).
* `integrations/botreg.py` - stdlib Python reader of the registry for Python tools (`botreg.ids(need="matrix")`).
* `bot herdr sync` - [herdr](https://herdr.dev) 0.9.5+: one workspace per group (`default` -> `bots`),
  one tab per enabled bot, labelled with its display name. A bot that already has a tab with that label
  in any workspace is left where it is. Dry run with `bot herdr status` or `--dry-run`.

## Sync interface

`bot export` (no `.tgz`) still writes registry entries plus a checksummed manifest; `bot import DIR` applies them, keeping the
higher `revision`. `bot export BOT -o FILE.tgz` and `bot import FILE.tgz` are portable aliases of `bot backup` / `bot restore`.
See DESIGN.md.

## Helpers it drives (optional)

`bot` delegates to these when they exist (names are configurable in `host.toml [cmd]`):
`hermes` (profiles), `bot-matrix-avatar` (shipped here; Python stdlib), `bot-desktop` (headless sway + wayvnc + Chromium), `bot-access` / `bot-sandbox-exec`
(bubblewrap sandbox with time-limited full access), `bot-matrix-login` (Matrix). Without them the
registry, menus and bar still work; the matching subcommands report what is missing.

## License

MIT
