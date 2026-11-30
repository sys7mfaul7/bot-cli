#!/usr/bin/env bash
# Self-contained test: builds a fake $HOME with two legacy profiles, a stub Hermes and a stub
# desktop helper, then exercises migrate / create / rename / delete / restore / export / import.
set -u; [ -n "${BOT_TEST_DEBUG:-}" ] && set -x
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME/.local/bin" "$HOME/.hermes/profiles" "$HOME/Pictures/alpha" "$HOME/Pictures/Bravo"
unset HERMES_HOME HERMES_REAL_HOME
B="$ROOT/bin/bot"; fail=0
ok() { printf 'ok   %s\n' "$*"; }; no() { printf 'FAIL %s\n' "$*"; fail=1; }
chk() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

mkprof() { local id=$1 cdp=$2 title=$3 p="$HOME/.hermes/profiles/$1"; mkdir -p "$p/memories" "$p/skills/web/search"
  printf 'model:\n  base_url: http://127.0.0.1:8095/v1\ndisplay:\n  skin: %s\nplugins:\n  enabled:\n    - honcho\n    - bot-sandbox\n\nbrowser:\n  backend: off\n  cdp_url: http://127.0.0.1:%s\nterminal:\n  backend: local\n  command_wrapper: %s/.local/bin/bot-sandbox-exec %s   # comment\n  cwd: %s/bots/%s/workspace\n' "$id" "$cdp" "$HOME" "$id" "$HOME" "$id" >"$p/config.yaml"
  printf 'description: test bot %s\nui_meta:\n  hermes-bots:\n    shape: cloud\n    color: hsl(1 2%% 3%%)\n    title: %s\n' "$id" "$title" >"$p/profile.yaml"
  printf '# skill\n' >"$p/skills/web/search/SKILL.md"; echo '{}' >"$p/mood.json"; mkdir -p "$HOME/bots/$id/home" "$HOME/bots/$id/workspace"; }
mkprof alpha 9333 Alpha; mkprof bravo 9334 "''"; mkdir -p "$HOME/.hermes/profiles/scratch"
cat >"$HOME/.local/bin/bot-desktop" <<'X'
#!/bin/sh
ports_of() { case "$1" in alpha) echo "5910 9333";; bravo) echo "5911 9334";; *) return 1;; esac; }
echo "bot-desktop $*"
X
cat >"$HOME/.local/bin/hermes" <<'X'
#!/bin/sh
[ "$1" = --version ] && { echo "hermes stub"; exit 0; }
if [ "$1 $2" = "profile create" ]; then n=$3; d="$HOME/.hermes/profiles/$n"; mkdir -p "$d"
  case " $* " in *" --clone-from "*) src=$(printf '%s\n' "$@" | awk 'p{print;exit} /--clone-from/{p=1}'); cp "$HOME/.hermes/profiles/$src/config.yaml" "$d/"; cp "$HOME/.hermes/profiles/$src/SOUL.md" "$d/" 2>/dev/null; cp -r "$HOME/.hermes/profiles/$src/skills" "$d/";;
  *) printf 'model:\n  provider: x\n' >"$d/config.yaml";; esac; exit 0; fi
echo "hermes stub: $*"
X
cat >"$HOME/.local/bin/bot-access" <<'X'
#!/bin/sh
echo "bot-access $*"
X
chmod +x "$HOME/.local/bin/"*
mkdir -p "$HOME/.local/share/bot-sandbox/plugin"; echo x >"$HOME/.local/share/bot-sandbox/plugin/plugin.yaml"

out=$("$B" migrate --dry-run 2>&1); chk "migrate dry-run finds 2" 'echo "$out" | grep -q "2 bot(s) found"'
chk "migrate dry-run skips scratch" 'echo "$out" | grep -q "scratch(no config.yaml"'
chk "dry-run wrote nothing" '[ -z "$(ls "$HOME/.config/bots/bots.d" 2>/dev/null)" ]'
"$B" migrate --write >/dev/null 2>&1
chk "registry written" '[ -f "$HOME/.config/bots/bots.d/alpha.toml" ] && [ -f "$HOME/.config/bots/bots.d/bravo.toml" ]'
chk "host.toml written" '[ -f "$HOME/.config/bots/host.toml" ]'
chk "bravo name from id" '[ "$("$B" show bravo name)" = Bravo ]'
chk "ports from legacy table" '[ "$("$B" ports bravo)" = "5911 9334" ]'
chk "picture alias Bravo" '[ "$("$B" show bravo ui.picture_aliases)" = Bravo ]'
if command -v python3 >/dev/null; then
  chk "registry is valid TOML" 'python3 -c "import tomllib,sys,glob; [tomllib.load(open(f,\"rb\")) for f in glob.glob(sys.argv[1]+\"/*.toml\")]" "$HOME/.config/bots/bots.d"'
  chk "host.toml valid TOML" 'python3 -c "import tomllib,sys; tomllib.load(open(sys.argv[1],\"rb\"))" "$HOME/.config/bots/host.toml"'
fi
chk "doctor passes" '"$B" doctor >/dev/null 2>&1'
chk "list tsv" '[ "$("$B" list --tsv | wc -l)" = 2 ]'
chk "list json" '"$B" list --json | python3 -c "import json,sys; assert len(json.load(sys.stdin))==2"'
chk "waybar json" '"$B" waybar | python3 -c "import json,sys; d=json.load(sys.stdin); assert \"locked\" in d[\"class\"]"'
mkdir -p "$HOME/.local/state/bot-access"; printf '{"mode": "full", "since": 1, "until": %s}' "$(( $(date +%s) + 600 ))" >"$HOME/.local/state/bot-access/alpha.json"
chk "waybar shows FULL" '"$B" waybar | grep -q "Alpha 9m\|Alpha 10m"'
chk "rows show full row" '"$B" rows | grep -q "^access:alpha"'
printf '{"mode": "full", "since": 1, "until": 5}' >"$HOME/.local/state/bot-access/alpha.json"
chk "expired grant = sandbox" '[ "$("$B" list --tsv | awk -F"\t" "\$1==\"alpha\"{print \$5}")" = sandbox ]'
rm -f "$HOME/.local/state/bot-access/alpha.json"
chk "services lines" '[ "$("$B" services | wc -l)" = 2 ] && "$B" services | grep -q "botdesk=alpha hide_down=yes"'
chk "resolve by name" '[ "$("$B" resolve ALPHA)" = alpha ]'

"$B" create "Carol Two" --from alpha --group lab >/dev/null 2>&1 || no "create exit"
nid=$("$B" resolve "carol two"); chk "create made opaque id ($nid)" '[[ "$nid" =~ ^bot-[0-9a-f]{6}$ ]]'
chk "create allocated next ports" '[ "$("$B" ports "$nid")" = "5912 9335" ]'
cy="$HOME/.hermes/profiles/$nid/config.yaml"
chk "config wrapper rewritten" 'grep -q "command_wrapper: $HOME/.local/bin/bot-sandbox-exec $nid$" "$cy"'
chk "config cwd rewritten" 'grep -q "cwd: $HOME/bots/$nid/workspace" "$cy"'
chk "config cdp rewritten" 'grep -q "cdp_url: http://127.0.0.1:9335" "$cy"'
chk "sandbox dirs 700" '[ "$(stat -c %a "$HOME/bots/$nid/home")" = 700 ]'
chk "fresh SOUL" 'grep -q "You are Carol Two" "$HOME/.hermes/profiles/$nid/SOUL.md"'
chk "plugin copied" '[ -f "$HOME/.hermes/profiles/$nid/plugins/bot-sandbox/plugin.yaml" ]'
chk "skills cloned" '"$B" skills "$nid" list | grep -q web/search'
chk "doctor clean after create" '"$B" doctor "$nid" >/dev/null 2>&1'
"$B" create "Delta" --no-template >/dev/null 2>&1; did=$("$B" resolve delta)
chk "no-template create adds terminal section" 'grep -q "^terminal:" "$HOME/.hermes/profiles/$did/config.yaml" && grep -q "^    - bot-sandbox" "$HOME/.hermes/profiles/$did/config.yaml"'
chk "duplicate name refused" '! "$B" create Delta --no-template >/dev/null 2>&1'

"$B" rename "$nid" "Echo" >/dev/null
chk "rename keeps id + alias" '[ "$("$B" resolve echo)" = "$nid" ] && [ "$("$B" resolve "carol two")" = "$nid" ] && [ -d "$HOME/bots/$nid" ]'
"$B" group set alpha companions >/dev/null; chk "group set" '[ "$("$B" show alpha group)" = companions ]'
"$B" disable bravo >/dev/null; chk "disable hides from list" '! "$B" list --ids | grep -qx bravo'; "$B" enable bravo >/dev/null

ex="$T/exp"; "$B" export --out "$ex" >/dev/null; chk "export manifest" '[ -f "$ex/manifest.toml" ] && [ "$(ls "$ex/bots" | wc -l)" = 4 ]'
chk "import keeps newer local" '"$B" import "$ex" 2>&1 | grep -q "keep  alpha"'
sed -i 's/^revision = .*/revision = 99/; s/^group = .*/group = "managed"/' "$ex/bots/alpha.toml"
chk "import rejects bad checksum" '"$B" import "$ex" 2>&1 | grep -q "alpha: checksum mismatch"'

"$B" --yes delete "$did" >/dev/null 2>&1
chk "delete archived" '[ ! -e "$HOME/.hermes/profiles/$did" ] && ls "$HOME/.local/share/bot-cli/archive" | grep -q "^$did-"'
arc=$(ls -d "$HOME/.local/share/bot-cli/archive/$did-"*); "$B" restore "$arc" >/dev/null
chk "restore" '[ -d "$HOME/.hermes/profiles/$did" ] && [ "$("$B" resolve delta)" = "$did" ]'
chk "orphans lists scratch" '"$B" orphans | grep -q scratch'
chk "migrate-ids plan" '"$B" migrate-ids --plan | grep -q "Alpha (alpha)"'
chk "agent refused" '! HERMES_HOME=x "$B" create Foo --no-template >/dev/null 2>&1'
exit $fail
