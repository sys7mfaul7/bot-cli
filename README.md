# bot-cli

`bot` is a small command line tool for running several local Hermes
agent profiles ("bots") on one machine, in the spirit of a bot-management app: each bot gets its own
profile, a private sandbox, a headless desktop with a browser, an optional Matrix account, a group, and
menu/bar entries, all driven from one local registry.

* Pure bash + coreutils + awk/sed. No Python needed for `bot` itself.
* One file per bot in `~/.config/bots/bots.d/<id>.toml`; host settings in `~/.config/bots/host.toml`.
* Bots get an **opaque, permanent id** (`bot-3f9a1c`). The name is a display field, so renaming never
  moves a directory.
* Nothing is hard-deleted by default: `bot delete` moves everything into an archive you can `bot restore`.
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
bot create "Ada" --group lab          # new id, Hermes profile, sandbox, desktop ports, menu + bar entries
bot create "Ada" --from bot-0a0a0a    # clone config + skills from another bot (SOUL.md is always fresh)
bot create "Ada" --matrix             # also run the Matrix login helper (prompts for the password)
bot edit ada soul|user|memory|config|profile|registry
bot skills ada list | add DIR | rm SKILL | edit SKILL
bot rename ada "Ada Lovelace"         # display name only; old name kept as an alias
bot group set ada research
bot sandbox ada status|unlock --for 30m|lock|reset
bot desktop ada start|view|stop|status
bot disable ada | bot enable ada
bot delete ada                        # archive (default); --purge asks you to type the id
bot restore ~/.local/share/bot-cli/archive/bot-3f9a1c-20260101T000000Z
bot menu                              # bemenu picker: chat, desktop, access, edit, skills, rename, group
```

## Front-ends

* `bot waybar` - JSON for one Waybar custom module (all bots, no per-bot config). See `integrations/`.
* `bot rows` / `bot services` - lines for dmenu/bemenu-style panels.
* `bot list --json|--tsv|--ids` - for anything else.

## Sync interface

`bot export` writes registry entries plus a checksummed manifest; `bot import` applies them, keeping the
higher `revision`. This is the contract a future central manager can use to own the data and push
copies to each host. See DESIGN.md.

## Helpers it drives (optional)

`bot` delegates to these when they exist (names are configurable in `host.toml [cmd]`):
`hermes` (profiles), `bot-desktop` (headless sway + wayvnc + Chromium), `bot-access` / `bot-sandbox-exec`
(bubblewrap sandbox with time-limited full access), `bot-matrix-login` (Matrix). Without them the
registry, menus and bar still work; the matching subcommands report what is missing.

## License

MIT
