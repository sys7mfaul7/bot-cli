#!/usr/bin/env bash
# Self-contained test: builds a fake $HOME with two legacy profiles, a stub Hermes and a stub
# desktop helper, then exercises migrate / create / rename / delete / restore / export / import.
set -u; [ -n "${BOT_TEST_DEBUG:-}" ] && set -x
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=${BOT_TEST_TMP:-$(mktemp -d)}; [ -n "${BOT_TEST_TMP:-}" ] || trap 'rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME/.local/bin" "$HOME/.hermes/profiles" "$HOME/Pictures/alpha" "$HOME/Pictures/Bravo"
unset HERMES_HOME HERMES_REAL_HOME
B="$ROOT/bin/bot"; fail=0
ok() { printf 'ok   %s\n' "$*"; }; no() { printf 'FAIL %s\n' "$*"; fail=1; }
chk() { if eval "$2"; then ok "$1"; else no "$1"; fi; }
same() { [ -f "$1" ] && [ -f "$2" ] && [ "$(sha256sum <"$1")" = "$(sha256sum <"$2")" ]; }
HAVE_PY=0; command -v python3 >/dev/null && HAVE_PY=1

mkprof() { local id=$1 cdp=$2 title=$3 p="$HOME/.hermes/profiles/$1"; mkdir -p "$p/memories" "$p/skills/web/search"
  printf 'model:\n  base_url: http://127.0.0.1:8095/v1\ndisplay:\n  skin: %s\nplugins:\n  enabled:\n    - honcho\n    - bot-sandbox\n\nbrowser:\n  backend: off\n  cdp_url: http://127.0.0.1:%s\nterminal:\n  backend: local\n  command_wrapper: %s/.local/bin/bot-sandbox-exec %s   # comment\n  cwd: %s/bots/%s/workspace\n' "$id" "$cdp" "$HOME" "$id" "$HOME" "$id" >"$p/config.yaml"
  printf 'description: test bot %s\nui_meta:\n  hermes-bots:\n    shape: cloud\n    color: hsl(1 2%% 3%%)\n    title: %s\n' "$id" "$title" >"$p/profile.yaml"
  printf '# skill\n' >"$p/skills/web/search/SKILL.md"; echo '{}' >"$p/mood.json"; mkdir -p "$HOME/bots/$id/home" "$HOME/bots/$id/workspace"; }
mkprof alpha 9333 Alpha; printf 'SECRET_TOKEN=do-not-copy\n' >"$HOME/.hermes/profiles/alpha/.env"; mkprof bravo 9334 "''"; mkdir -p "$HOME/.hermes/profiles/scratch"
cat >"$HOME/.local/bin/bot-desktop" <<'X'
#!/bin/sh
ports_of() { case "$1" in alpha) echo "5910 9333";; bravo) echo "5911 9334";; *) return 1;; esac; }
echo "bot-desktop $*"
X
cat >"$HOME/.local/bin/hermes" <<'X'
#!/bin/sh
[ "$1" = --version ] && { echo "hermes stub"; exit 0; }
P=""; [ "$1" = -p ] && { P=$2; shift 2; }
A="$HOME/.hermes/hermes-agent"
if [ "$1 $2" = "skills install" ]; then n=$3; d="$HOME/.hermes/profiles/$P/skills"
  case "$n" in official/*) rel=${n#official/}; src="$A/optional-skills/$rel";; *) src=$(find "$A/skills" -type d -name "$n" | head -1); rel=${src#$A/skills/};; esac
  [ -f "$src/SKILL.md" ] || { echo "not found: $n"; exit 1; }
  mkdir -p "$d/$(dirname "$rel")" && cp -r "$src" "$d/$rel" && echo "${n##*/}:abc" >>"$d/.bundled_manifest"; exit 0; fi
if [ "$1 $2" = "profile alias" ]; then printf '#!/bin/sh\nexec hermes -p %s "$@"\n' "$3" >"$HOME/.local/bin/$5"; chmod +x "$HOME/.local/bin/$5"; exit 0; fi
if [ "$1 $2" = "profile create" ]; then n=$3; d="$HOME/.hermes/profiles/$n"; mkdir -p "$d"
  case " $* " in *" --clone-from "*) src=$(printf '%s\n' "$@" | awk 'p{print;exit} /--clone-from/{p=1}'); cp "$HOME/.hermes/profiles/$src/config.yaml" "$d/"; cp "$HOME/.hermes/profiles/$src/SOUL.md" "$d/" 2>/dev/null; cp -r "$HOME/.hermes/profiles/$src/skills" "$d/";;
  *) printf 'model:\n  provider: x\n_config_version: 7\n' >"$d/config.yaml"; printf 'description: x\n' >"$d/profile.yaml";; esac; exit 0; fi
echo "hermes stub: $*"
X
cat >"$HOME/.local/bin/bot-access" <<'X'
#!/bin/sh
echo "bot-access $*"
X
chmod +x "$HOME/.local/bin/"*
# a small fake Hermes skill tree: the template baseline, every role's skills, an Apple skill and one optional skill
HA="$HOME/.hermes/hermes-agent"; mksk() { mkdir -p "$HA/$1" && printf -- '---\nname: %s\n---\n' "${1##*/}" >"$HA/$1/SKILL.md"; }
for s in autonomous-ai-agents/hermes-agent autonomous-ai-agents/computer-use web/blocked-page-recovery apple/apple-notes; do mksk "skills/$s"; done
for s in $(cat "$ROOT"/library/roles/*.toml | sed -n 's/^skills = \[\(.*\)\]/\1/p' | tr -d '" ' | tr ',' '\n' | sort -u); do mksk "skills/misc/$s"; done
mksk optional-skills/research/searxng-search
mkdir -p "$HOME/.local/share/bot-sandbox/plugin"; echo x >"$HOME/.local/share/bot-sandbox/plugin/plugin.yaml"

out=$("$B" migrate --dry-run 2>&1); chk "migrate dry-run finds 2" 'echo "$out" | grep -q "2 bot(s) found"'
chk "migrate dry-run skips scratch" 'echo "$out" | grep -q "scratch(no config.yaml"'
chk "dry-run wrote nothing" '[ -z "$(ls "$HOME/.config/bots/bots.d" 2>/dev/null)" ]'
chk "global --dry-run before the command" '"$B" --dry-run create Zulu 2>&1 | grep -q "creating Zulu" && ! "$B" resolve zulu >/dev/null 2>&1'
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
[ $HAVE_PY = 1 ] && chk "list json" '"$B" list --json | python3 -c "import json,sys; assert len(json.load(sys.stdin))==2"'
[ $HAVE_PY = 1 ] && chk "waybar json" '"$B" waybar | python3 -c "import json,sys; d=json.load(sys.stdin); assert \"locked\" in d[\"class\"]"'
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
n0=$(ls "$HOME/.config/bots/bots.d" | wc -l); out=$("$B" create Delta --no-template 2>&1)
chk "existing name is finished, not duplicated" '[ "$(ls "$HOME/.config/bots/bots.d" | wc -l)" = "$n0" ] && echo "$out" | grep -q "exists: checking what is missing"'

"$B" rename "$nid" "Echo" >/dev/null
chk "rename keeps id + alias" '[ "$("$B" resolve echo)" = "$nid" ] && [ "$("$B" resolve "carol two")" = "$nid" ] && [ -d "$HOME/bots/$nid" ]'
"$B" group set alpha companions >/dev/null; chk "group set" '[ "$("$B" show alpha group)" = companions ]'
"$B" disable bravo >/dev/null; chk "disable hides from list" '! "$B" list --ids | grep -qx bravo'; "$B" enable bravo >/dev/null

ex="$T/exp"; "$B" export --out "$ex" >/dev/null; chk "export manifest" '[ -f "$ex/manifest.toml" ] && [ "$(ls "$ex/bots" | wc -l)" = 4 ]'
chk "import keeps newer local" '"$B" import "$ex" 2>&1 | grep -q "keep  alpha"'
sed -i 's/^revision = .*/revision = 99/; s/^group = .*/group = "managed"/' "$ex/bots/alpha.toml"
chk "import rejects bad checksum" '"$B" import "$ex" 2>&1 | grep -q "alpha: checksum mismatch"'

"$B" backup "$did" -o "$T/delta.tgz" >/dev/null
chk "backup tgz written mode 600" '[ -f "$T/delta.tgz" ] && [ "$(stat -c %a "$T/delta.tgz")" = 600 ]'
"$B" --yes delete "$did" >/dev/null 2>&1
chk "delete removes profile and registry" '[ ! -e "$HOME/.hermes/profiles/$did" ] && [ ! -f "$HOME/.config/bots/bots.d/$did.toml" ]'
"$B" restore "$T/delta.tgz" >/dev/null
chk "restore from tgz" '[ -d "$HOME/.hermes/profiles/$did" ] && [ "$("$B" resolve delta)" = "$did" ]'
chk "orphans lists scratch" '"$B" orphans | grep -q scratch'
chk "migrate-ids plan" '"$B" migrate-ids --plan | grep -q "Alpha (alpha)"'
chk "agent refused" '! HERMES_HOME=x "$B" create Foo --no-template >/dev/null 2>&1'

# ---- 0.2: built-in template, library, avatars, appearance
HT="$HOME/.config/bots/host.toml"
sed -i 's|^base_url = .*|base_url = "http://127.0.0.1:8095/v1"|' "$HT"
chk "clone did not copy .env" '! grep -q do-not-copy "$HOME/.hermes/profiles/$nid/.env" 2>/dev/null'
"$B" create "Foxtrot" --role technician --personality direct --presence feminine >/dev/null 2>&1 || no "builtin create exit"
fid=$("$B" resolve foxtrot); fp="$HOME/.hermes/profiles/$fid"
chk "builtin config rendered" 'grep -q "base_url: http://127.0.0.1:8095/v1" "$fp/config.yaml" && ! grep -q "{{" "$fp/config.yaml" "$fp/profile.yaml" "$fp/SOUL.md"'
chk "config version carried" 'grep -q "^_config_version: 7" "$fp/config.yaml" && [ -f "$fp/config.yaml.hermes-default" ]'
chk "builtin wrapper/cdp" 'grep -q "command_wrapper: $HOME/.local/bin/bot-sandbox-exec $fid$" "$fp/config.yaml" && grep -q "cdp_url: http://127.0.0.1:$("$B" ports "$fid" | cut -d" " -f2)" "$fp/config.yaml"'
chk "profile.yaml title" 'grep -q "title: '"'"'Foxtrot'"'"'" "$fp/profile.yaml"'
chk "SOUL composed from library" 'grep -q "hands-on technician" "$fp/SOUL.md" && grep -q "Lead with the answer" "$fp/SOUL.md" && grep -q "she/her" "$fp/SOUL.md"'
chk "env starter 600, no values" '[ "$(stat -c %a "$fp/.env")" = 600 ] && [ -f "$fp/.env.example" ] && ! grep -q "^[A-Z_]*=." "$fp/.env.example"'
chk "registry persona" '[ "$("$B" show "$fid" persona.role)" = technician ] && [ "$("$B" show "$fid" template)" = builtin:default ]'
if command -v python3 >/dev/null; then chk "builtin config is YAML" 'python3 -c "import sys,yaml; yaml.safe_load(open(sys.argv[1]))" "$fp/config.yaml" 2>/dev/null || ! python3 -c "import yaml" 2>/dev/null'; fi
chk "generic avatar installed" '[ -f "$HOME/Pictures/$fid/avatar.png" ] && [ -f "$fp/assets/avatar.png" ] && [ -f "$fp/assets/portrait.jpg" ] && [ "$(ls "$HOME/Pictures/$fid/moods" | wc -l)" = 12 ]'
chk "generic avatar is the feminine set" 'same "$HOME/Pictures/$fid/avatar.png" "$ROOT/avatars/generic/feminine/avatar.png"'
chk "avatar show" '"$B" avatar show "$fid" | grep -q "generic .*avatar.png"'
chk "unknown role refused" '! "$B" create Golf --role astronaut >/dev/null 2>&1'
chk "library list" '"$B" library list | grep -q "technician" && "$B" library list examples | grep -q "01-friendly-professional"'
chk "library show" '"$B" library show presence neutral | grep -q they/them'
"$B" template init mine >/dev/null; chk "template init" '[ -f "$HOME/.config/bots/templates/hermes/mine/SOUL.md.tmpl" ] && "$B" template list | grep -q "mine.*(local)"'
printf '# {{NAME}} custom\n' >"$HOME/.config/bots/templates/hermes/mine/SOUL.md.tmpl"
"$B" create Hotel --template mine >/dev/null 2>&1; hid=$("$B" resolve hotel)
chk "create from local template" 'grep -q "^# Hotel custom" "$HOME/.hermes/profiles/$hid/SOUL.md"'
sed -i 's/^template_bot = .*/template_bot = "alpha"/' "$HT"
io=$("$B" create India 2>&1)
chk "template_bot naming a bot is not cloned" 'echo "$io" | grep -q "cloning is opt-in" && [ -f "$HOME/.hermes/profiles/$("$B" resolve india)/.env" ] && ! grep -q do-not-copy "$HOME/.hermes/profiles/$("$B" resolve india)/.env"'
sed -i 's/^template_bot = .*/template_bot = "builtin"/' "$HT"
# avatar set / reset
cp "$ROOT/avatars/generic/masculine/moods/curious.png" "$T/custom.png"; printf 'x' >>"$T/custom.png"
ao=$("$B" avatar set "$fid" "$T/custom.png" 2>&1)
chk "avatar set hints that moods are still generic" 'echo "$ao" | grep -q "mood images for .* are still generic" && echo "$ao" | grep -q "bot appearance $fid --example N --moods"'
chk "doctor flags custom avatar + generic moods" '"$B" doctor "$fid" 2>&1 | grep -q "custom avatar but [0-9]*/[0-9]* mood images are generic"'
chk "avatar set" 'same "$T/custom.png" "$HOME/Pictures/$fid/avatar.png" && same "$T/custom.png" "$fp/assets/avatar.png" && [ "$("$B" show "$fid" ui.avatar)" = custom ]'
chk "avatar set rejects non-image" '! "$B" avatar set "$fid" "$HT" >/dev/null 2>&1'
"$B" avatar reset "$fid" >/dev/null
chk "avatar reset keeps backup" 'same "$HOME/Pictures/$fid/avatar.png" "$ROOT/avatars/generic/feminine/avatar.png" && ls "$HOME/Pictures/$fid/" | grep -q "avatar.png.bak-botcli-"'
cp "$T/custom.png" "$HOME/Pictures/$fid/moods/sad.png"; "$B" avatar init "$fid" >/dev/null
chk "avatar init keeps custom moods" 'same "$T/custom.png" "$HOME/Pictures/$fid/moods/sad.png"'
chk "matrix avatar needs a terminal" '"$B" matrix avatar "$fid" </dev/null 2>&1 | grep -q "Matrix is off"'
# appearance
chk "appearance refuses NSFW" '"$B" appearance "$fid" --prompt "nude beach" 2>&1 | grep -q "not safe for work"'
out=$("$B" appearance "$fid" --example 2 --dry-run 2>&1)
chk "appearance dry-run uses example + SFW" 'echo "$out" | grep -q "workbench" && echo "$out" | grep -q "safe for work" && echo "$out" | grep -q "a friendly adult woman"'
chk "appearance dry-run asks for one person and rejects twins" 'echo "$out" | grep -q "one person only" && echo "$out" | grep -q "solo" && echo "$out" | grep -q "a single subject" && echo "$out" | grep -q "two people" && echo "$out" | grep -q "twins"'
chk "appearance discovers backend from config" 'echo "$out" | grep -q "config.yaml image_gen"'
sed -i 's|^url = .*|url = "https://images.example.com/v1"|' "$HT"
chk "appearance refuses non-local" '"$B" appearance "$fid" --example 1 2>&1 | grep -q "not local"'
sed -i 's|^url = .*|url = "http://127.0.0.1:1/v1"|' "$HT"
"$B" appearance "$fid" --example 1 >"$T/down.txt" 2>&1; rc=$?
chk "appearance: backend down -> exit 4 + start hint" '[ $rc = 4 ] && grep -q "sd-serve" "$T/down.txt"'
if command -v python3 >/dev/null && command -v curl >/dev/null; then
  python3 "$ROOT/tests/mock_backend.py" "$T/port" "$T/req.log" "$ROOT/avatars/generic/neutral/avatar.png" & MPID=$!
  for i in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/port" ] && break; sleep 0.3; done; MP=$(cat "$T/port")
  sed -i "s|^url = .*|url = \"http://127.0.0.1:$MP/v1\"|" "$HT"
  "$B" appearance "$fid" --prompt "short curly hair, green scarf" --moods --seed 42 >"$T/gen.txt" 2>&1 || no "appearance run: $(tail -3 "$T/gen.txt")"
  chk "appearance saved <id>_sdlocal_ portrait" 'ls "$HOME/Pictures/$fid/" | grep -Eq "^${fid}_sdlocal_[0-9]{8}_[0-9]{6}_[0-9a-f]{8}\.png$"'
  chk "request is SFW with negative prompt + seed" 'grep -q "safe for work" "$T/req.log" && grep -q "negative_prompt" "$T/req.log" && grep -q "\\\\\"seed\\\\\": 42" "$T/req.log" && grep -q "one person only" "$T/req.log" && grep -q "twins" "$T/req.log"'
  chk "moods replaced generic, kept custom" '! same "$HOME/Pictures/$fid/moods/tender.png" "$ROOT/avatars/generic/feminine/moods/tender.png" && same "$T/custom.png" "$HOME/Pictures/$fid/moods/sad.png" && ls "$HOME/Pictures/$fid/moods/_sdlocal/"*/sad.png >/dev/null'
  chk "appearance recorded" '[ "$("$B" show "$fid" ui.appearance_seed)" = 42 ]'
  # ComfyUI path
  printf '{"3": {"class_type": "KSampler", "inputs": {"seed": {{SEED}}, "text": "{{PROMPT}}", "neg": "{{NEGATIVE}}", "w": {{WIDTH}}, "h": {{HEIGHT}}}}}\n' >"$T/wf.json"
  sed -i "s|^kind = .*|kind = \"comfyui\"\ncomfy_workflow = \"$T/wf.json\"|; s|^url = .*|url = \"http://127.0.0.1:$MP\"|" "$HT"
  "$B" appearance "$fid" --example 3 --seed 7 >"$T/comfy.txt" 2>&1 || no "comfy run: $(tail -3 "$T/comfy.txt")"
  chk "comfyui workflow filled + result saved" 'grep -q "\"/prompt\"" "$T/req.log" && grep -q "\"seed\": 7" "$T/req.log" && [ "$(ls "$HOME/Pictures/$fid/" | grep -c "_sdlocal_")" -ge 2 ]'
  # Matrix avatar helper (mock homeserver)
  printf '# x\nMATRIX_HOMESERVER=http://127.0.0.1:%s\nMATRIX_USER_ID=@fox:example.test\nMATRIX_ACCESS_TOKEN="tok-123"\n#OFF# MATRIX_ACCESS_TOKEN=old\n' "$MP" >"$T/mx.env"
  mkdir -p "$T/mxprof"; cp "$T/mx.env" "$T/mxprof/.env"
  mo=$("$ROOT/bin/bot-matrix-avatar" "$T/mxprof" "$ROOT/avatars/generic/neutral/avatar.png" 2>&1)
  chk "matrix avatar helper uploads + sets avatar_url" 'echo "$mo" | grep -q "mxc://example.test/abc" && grep -q "avatar_url" "$T/req.log" && grep -q "%40fox%3Aexample.test" "$T/req.log"'
  chk "matrix helper never prints the token" '! echo "$mo" | grep -q tok-123'
  kill $MPID 2>/dev/null
fi
# ---------------------------------------------------------------- autostart / mood / botreg / herdr
chk "list --with autostart (migrated legacy bots keep autostart)" '"$B" list --ids --with autostart | grep -qx alpha'
"$B" desktop alpha autostart off >/dev/null 2>&1
chk "desktop autostart off" '! "$B" list --ids --with autostart | grep -qx alpha && [ "$("$B" desktop alpha autostart)" = false ]'
"$B" desktop alpha autostart on >/dev/null 2>&1
chk "desktop autostart on" '"$B" list --ids --with autostart | grep -qx alpha'
"$B" mood bravo on >/dev/null 2>&1
chk "mood on" '[ "$("$B" mood bravo)" = true ] && "$B" list --ids --with mood | grep -qx bravo'
if [ $HAVE_PY = 1 ]; then
  chk "botreg reads the registry like bot list" '[ "$(python3 "$ROOT/integrations/botreg.py" ids)" = "$("$B" list --ids)" ]'
  chk "botreg --with autostart matches" '[ "$(python3 "$ROOT/integrations/botreg.py" ids --with autostart)" = "$("$B" list --ids --with autostart)" ]'
  chk "botreg names" 'python3 "$ROOT/integrations/botreg.py" names | grep -q "^bravo	bravo"'
fi
HD="$T/herdr"; mkdir -p "$HD"; : >"$HD/log"
printf 'w1\t~\n' >"$HD/ws"; printf 'w1\tw1:t1\tAlpha\n' >"$HD/tabs"; echo 5 >"$HD/n"
cat >"$HOME/.local/bin/herdr" <<X
#!/bin/sh
D="$HD"; echo "\$*" >>"\$D/log"
n=\$(cat "\$D/n"); n=\$((n+1)); echo \$n >"\$D/n"
lab() { while [ \$# -gt 0 ]; do [ "\$1" = --label ] && { echo "\$2"; return; }; shift; done; }
case "\$1 \$2" in
  "workspace list") printf '{"id":"x","result":{"type":"workspace_list","workspaces":['; sep=; while IFS='	' read -r w l; do printf '%s{"label":"%s","workspace_id":"%s"}' "\$sep" "\$l" "\$w"; sep=,; done <"\$D/ws"; echo ']}}';;
  "tab list") w=\$4; printf '{"id":"x","result":{"tabs":['; sep=; while IFS='	' read -r tw t l; do [ "\$tw" = "\$w" ] || continue; printf '%s{"label":"%s","tab_id":"%s","workspace_id":"%s"}' "\$sep" "\$l" "\$t" "\$tw"; sep=,; done <"\$D/tabs"; echo '],"type":"tab_list"}}';;
  "workspace create") w=w\$n; l=\$(lab "\$@"); printf '%s\t%s\n' "\$w" "\$l" >>"\$D/ws"; printf '%s\t%s:t1\t%s\n' "\$w" "\$w" "" >>"\$D/tabs"
     echo '{"id":"x","result":{"type":"workspace_created","workspace":{"label":"'"\$l"'","workspace_id":"'\$w'"},"tab":{"tab_id":"'\$w':t1","workspace_id":"'\$w'"},"root_pane":{"agent_status":"unknown","pane_id":"'\$w':p1","scroll":{"offset_from_bottom":0},"tab_id":"'\$w':t1"}}}';;
  "tab create") w=\$4; l=\$(lab "\$@"); t=\$w:t\$n; printf '%s\t%s\t%s\n' "\$w" "\$t" "\$l" >>"\$D/tabs"
     echo '{"id":"x","result":{"type":"tab_created","tab":{"label":"'"\$l"'","tab_id":"'\$t'"},"root_pane":{"pane_id":"'\$w':p'\$n'","tab_id":"'\$t'"}}}';;
  "tab rename") t=\$3; shift 3; awk -F'\t' -v OFS='\t' -v t="\$t" -v l="\$*" '\$2==t{\$3=l}1' "\$D/tabs" >"\$D/tabs.n" && mv "\$D/tabs.n" "\$D/tabs"; echo '{"id":"x","result":{}}';;
  "pane run") echo '{"id":"x","result":{}}';;
  *) echo '{"id":"x","error":{"message":"unsupported"}}'; exit 1;;
esac
X
chmod +x "$HOME/.local/bin/herdr"; export PATH="$HOME/.local/bin:$PATH"
ho=$("$B" herdr sync --dry-run 2>&1)
chk "herdr dry-run keeps a tab that lives elsewhere" 'echo "$ho" | grep -q "keep  Alpha: already has a tab in workspace .~."'
chk "herdr dry-run plans the workspace + tabs" 'echo "$ho" | grep -q "would: herdr workspace create --label .bots." && echo "$ho" | grep -q "tab .Bravo."'
chk "herdr dry-run changed nothing" '! grep -q "create\|rename\|pane run" "$HD/log"'
ho=$("$B" herdr sync --run 2>&1)
chk "herdr sync creates workspace bots" 'grep -q "workspace create --label bots" "$HD/log" && grep -q "	bots$" "$HD/ws"'
chk "herdr first bot takes the new workspace tab" 'grep -q "tab rename w[0-9]*:t1 Bravo" "$HD/log"'
chk "herdr --run starts the bot chat in its pane" 'grep -q "pane run w[0-9]*:p1 hermes -p bravo" "$HD/log"'
nt=$(wc -l <"$HD/tabs"); ho2=$("$B" herdr sync 2>&1)
chk "herdr sync is idempotent" '[ "$(wc -l <"$HD/tabs")" = "$nt" ] && echo "$ho2" | grep -q "0 created"'
chk "herdr never closes anything" '! grep -q "close\|stop\|kill" "$HD/log"'

# ---- 0.4: roles -> minimal skills, Hermes display name, legacy adoption, templates
"$B" create "Quebec" --role technician --presence neutral >/dev/null 2>&1 || no "quebec create exit"
iid=$("$B" resolve quebec); ip="$HOME/.hermes/profiles/$iid"
want="blocked-page-recovery codebase-inspection computer-use github hermes-agent python-debugpy requesting-code-review systematic-debugging test-driven-development"
chk "new bot gets template baseline + role skills only" '[ "$("$B" skills "$iid" list | sed "s|.*/||" | sort | tr "\n" " " | sed "s/ $//")" = "$want" ]'
chk "no Apple skills in the baseline" '! "$B" skills "$iid" list | grep -q apple'
chk "Hermes display_name = name" 'grep -qx "display_name: '"'"'Quebec'"'"'" "$ip/profile.yaml"'
chk "skin shows the name" 'grep -q "agent_name: '"'"'Quebec'"'"'" "$ip/skins/$iid.yaml" && grep -q "^  skin: $iid" "$ip/config.yaml"'
chk "launcher alias quebec -> hermes -p id" 'grep -q -- "-p $iid" "$HOME/.local/bin/quebec"'
chk "template baseline toolsets in config" 'grep -q "^platform_toolsets:" "$ip/config.yaml" && grep -q "cli: \[hermes-cli\]" "$ip/config.yaml"'
chk "SOUL has the skills-on-demand rule" 'grep -q "Skills on demand" "$ip/SOUL.md" && grep -q "bot skills $iid add SKILL" "$ip/SOUL.md"'
chk "AGENTS.md in the workspace" 'grep -q "Skills on demand" "$HOME/bots/$iid/workspace/AGENTS.md"'
chk "doctor: toolsets + display name ok" '"$B" doctor "$iid" 2>&1 | grep -q "baseline toolsets on" && "$B" doctor "$iid" 2>&1 | grep -q "Hermes display name Quebec"'
"$B" rename "$iid" "Juliet" >/dev/null 2>&1
chk "rename relabels Hermes (display_name, skin, alias)" 'grep -qx "display_name: '"'"'Juliet'"'"'" "$ip/profile.yaml" && grep -q "agent_name: '"'"'Juliet'"'"'" "$ip/skins/$iid.yaml" && grep -q -- "-p $iid" "$HOME/.local/bin/juliet"'
chk "label is idempotent" '"$B" label "$iid" >/dev/null 2>&1 && [ "$(ls "$ip"/profile.yaml.bak-botcli-* 2>/dev/null | wc -l)" -le 1 ]'
chk "rename backed up profile.yaml" 'ls "$ip"/profile.yaml.bak-botcli-* >/dev/null 2>&1'
"$B" skills "$iid" add pdf >/dev/null 2>&1
chk "skills add one" '"$B" skills "$iid" list | grep -q "/pdf$" && [ "$("$B" skills "$iid" count)" = 10 ]'
"$B" skills "$iid" remove pdf github >/dev/null 2>&1
chk "skills remove two (archived)" '! "$B" skills "$iid" list | grep -q "/pdf$\|/github$" && ls "$HOME/.local/share/bot-cli/archive/skills" | grep -q "$iid-github"'
chk "skills add unknown fails" '! "$B" skills "$iid" add no-such-skill >/dev/null 2>&1'
chk "skills add official" '"$B" skills "$iid" add official/research/searxng-search >/dev/null 2>&1 && "$B" skills "$iid" list | grep -q searxng-search'
chk "skills diff shows the missing role skill" '"$B" skills "$iid" diff | grep -q "missing.*github"'
"$B" create "Juliet" --role technician >/dev/null 2>&1
chk "create on an existing bot finishes it (github back)" '"$B" skills "$iid" list | grep -q "/github$" && [ "$(ls "$HOME/.config/bots/bots.d" | grep -c "$iid")" = 1 ]'
chk "skills catalog" '"$B" skills catalog searx | grep -q "official/research/searxng-search"'

chk "role list shows skill counts" '"$B" role list | grep -q "technician .*6 skills"'
chk "role create validates skills" '! "$B" role create ops --skills github,no-such-skill >/dev/null 2>&1'
"$B" role create ops --from technician --add pdf --remove github --summary "Ops helper" >/dev/null 2>&1
chk "role create from + add/remove" 'grep -q "\"pdf\"" "$HOME/.config/bots/library/roles/ops.toml" && ! grep -q "\"github\"" "$HOME/.config/bots/library/roles/ops.toml" && grep -q "summary: Ops helper" "$HOME/.config/bots/library/roles/ops.md"'
"$B" role export ops --out "$T/ops.role.md" >/dev/null
sed -i 's/^summary: .*/summary: Imported ops/' "$T/ops.role.md"; "$B" role import "$T/ops.role.md" --name ops2 >/dev/null 2>&1
chk "role export/import round trip" '[ "$(sed -n "s/^skills = //p" "$HOME/.config/bots/library/roles/ops2.toml")" = "$(sed -n "s/^skills = //p" "$HOME/.config/bots/library/roles/ops.toml")" ] && "$B" role show ops2 | grep -q "Imported ops"'
"$B" create "Kilo" --role ops >/dev/null 2>&1; kid=$("$B" resolve kilo)
chk "create with a custom role" '"$B" skills "$kid" list | grep -q "/pdf$" && ! "$B" skills "$kid" list | grep -q "/github$"'

"$B" template create fromalpha --from-bot alpha >/dev/null 2>&1
chk "template from a bot: placeholders, no secrets" '[ -f "$HOME/.config/bots/templates/hermes/fromalpha/config.yaml.tmpl" ] && grep -q "{{WRAPPER}}" "$HOME/.config/bots/templates/hermes/fromalpha/config.yaml.tmpl" && ! grep -rq do-not-copy "$HOME/.config/bots/templates/hermes/fromalpha"'
"$B" template export default --out "$T/def.botcli-template" >/dev/null 2>&1
chk "template export has no .env or memories" 'grep -q "^@file .* config.yaml.tmpl$" "$T/def.botcli-template" && ! grep -q "^@file .* \.env$\|^@file .* memories/" "$T/def.botcli-template"'
"$B" template import "$T/def.botcli-template" --name imported >/dev/null 2>&1
chk "template import round trip" 'same "$HOME/.config/bots/templates/hermes/imported/SOUL.md.tmpl" "$ROOT/templates/hermes/default/SOUL.md.tmpl" && grep -q "^name = \"imported\"" "$HOME/.config/bots/templates/hermes/imported/TEMPLATE.toml"'
printf '#bot-cli-bundle 1 template evil\n@file 644 ../x\nAAAA\n@end\n' >"$T/evil.botcli-template"
chk "template import refuses ../ paths" '! "$B" template import "$T/evil.botcli-template" >/dev/null 2>&1 && [ ! -e "$HOME/.config/bots/templates/hermes/x" ]'
chk "template show lists baseline skills" '"$B" template show default | grep -q "baseline skills: hermes-agent computer-use blocked-page-recovery"'

# rebase dry-run changes nothing
snap() { (cd "$1" && find . -type f ! -name "*.bak-botcli-*" -print0 | sort -z | xargs -0 sha256sum) | sha256sum; }
s0=$(snap "$ip"); rb=$("$B" --dry-run template apply "$iid" --role assistant --prune 2>&1)
chk "rebase dry-run plans skills + changes nothing" 'echo "$rb" | grep -q "would add pdf" && echo "$rb" | grep -q "archive .*github" && [ "$(snap "$ip")" = "$s0" ]'

# legacy adoption: alpha (registered by migrate) and golf (an unregistered profile)
ap="$HOME/.hermes/profiles/alpha"; mkdir -p "$ap/logs" "$ap/sessions"; echo a >"$ap/memories/MEMORY.md"
a0=$(snap "$ap"); p0=$(snap "$HOME/Pictures/alpha")
ad=$("$B" adopt alpha --role companion 2>&1)
chk "adopt: verified unchanged" 'echo "$ad" | grep -q "verified: .* byte-for-byte unchanged" && [ "$(snap "$ap")" = "$a0" ] && [ "$(snap "$HOME/Pictures/alpha")" = "$p0" ]'
chk "adopt: registry legacy/adopted/template/role" '[ "$("$B" show alpha legacy)" = true ] && [ "$("$B" show alpha adopted)" = true ] && [ "$("$B" show alpha template)" = legacy ] && [ "$("$B" show alpha persona.role)" = companion ]'
chk "adopt: manifests kept, .env hashed not printed" 'm=$(ls "$HOME/.local/state/bot-cli/manifests/"alpha-*-before.sha256) && grep -q " \./\.env$" $m && ! grep -rq do-not-copy "$HOME/.local/state/bot-cli/manifests"'
mkdir -p "$ap/cron"; echo 1 >"$ap/cron/ticker_heartbeat"; echo x >"$ap/state.db"; echo y >"$ap/logs/agent.log"; echo z >"$ap/sessions/s.json"
chk "manifest ignores volatile state" '"$B" manifest verify alpha "$(ls "$HOME/.local/state/bot-cli/manifests/"alpha-*-after.sha256)" >/dev/null'
echo changed >>"$ap/memories/MEMORY.md"
chk "manifest catches a real change" '"$B" manifest verify alpha "$(ls "$HOME/.local/state/bot-cli/manifests/"alpha-*-after.sha256)" | grep -q "changed .*memories/MEMORY.md"'
echo a >"$ap/memories/MEMORY.md"
mkprof golf 9339 Golf; g0=$(snap "$HOME/.hermes/profiles/golf")
chk "adopt an unregistered profile" '"$B" adopt golf >/dev/null 2>&1 && [ "$("$B" show golf template)" = legacy ] && [ "$(snap "$HOME/.hermes/profiles/golf")" = "$g0" ]'
a1=$(snap "$ap")
chk "legacy: avatar set refused" '! "$B" avatar set alpha "$ROOT/avatars/generic/neutral/avatar.png" >/dev/null 2>&1'
chk "legacy: avatar reset/init/sync refused" '! "$B" avatar reset alpha >/dev/null 2>&1 && ! "$B" avatar init alpha >/dev/null 2>&1 && ! "$B" avatar sync alpha >/dev/null 2>&1'
chk "legacy: appearance refused" '! "$B" appearance alpha --example 1 >/dev/null 2>&1'
chk "legacy: mood refused" '! "$B" mood alpha off >/dev/null 2>&1'
chk "legacy: skills sync / template apply / provision refused" '! "$B" skills alpha sync >/dev/null 2>&1 && ! "$B" template apply alpha >/dev/null 2>&1 && ! "$B" provision alpha >/dev/null 2>&1'
chk "legacy: create NAME refuses to finish it" '! "$B" create Alpha >/dev/null 2>&1'
"$B" apply >/dev/null 2>&1; "$B" rename alpha "Alfa" >/dev/null 2>&1
chk "legacy: apply + rename leave files alone" '[ "$(snap "$ap")" = "$a1" ] && [ "$("$B" show alpha name)" = Alfa ]'
chk "legacy: --force-legacy lets mood through" '"$B" --force-legacy mood alpha off >/dev/null 2>&1 && [ "$("$B" show alpha mood.enabled)" = false ]'
m1=$(mktemp); "$B" manifest alpha --out "$m1" >/dev/null; "$B" skills alpha add pdf >/dev/null 2>&1
chk "legacy: skills add changes only that skill" '[ -z "$("$B" manifest verify alpha "$m1" | grep -v "skills/misc/pdf/\|skills/.bundled_manifest\|differs from")" ] && "$B" skills alpha list | grep -q "/pdf$"'
chk "legacy: skills remove changes only that skill" '"$B" skills alpha remove pdf >/dev/null 2>&1 && [ -z "$("$B" manifest verify alpha "$m1" | grep -v "skills/.bundled_manifest\|differs from")" ]'
chk "doctor: legacy bots are not config-checked" '"$B" doctor alpha 2>&1 | grep -q "legacy bot (template legacy, role companion)"'
[ $HAVE_PY = 1 ] && chk "list json carries legacy/template/role" '"$B" list --json | python3 -c "import json,sys; d={b[\"id\"]:b for b in json.load(sys.stdin)}; assert d[\"alpha\"][\"legacy\"] and d[\"alpha\"][\"template\"]==\"legacy\""'

# ---- 0.5: Honcho / voice / vision features and defaults
qc="$ip/config.yaml"
chk "template features: honcho memory + per-bot honcho.json" 'grep -q "^  provider: .honcho." "$qc" && grep -q "\"workspace\": \"$iid\"" "$ip/honcho.json" && grep -q "\"aiPeer\": \"$iid\"" "$ip/honcho.json" && grep -q "\"peerName\": \"owner\"" "$ip/honcho.json" && [ "$(stat -c %a "$ip/honcho.json")" = 600 ]'
chk "template features: Kokoro voice by presence" 'grep -q "^tts:" "$qc" && grep -q "voice: af_sky" "$qc" && grep -q "base_url: http://127.0.0.1:8880/v1" "$qc" && grep -q "^  auto_tts: true" "$qc"'
chk "no whisper-stt here -> no stt block" '! grep -q "^stt:" "$qc"'
chk "template features: vision at llm-router" 'grep -q "^auxiliary:" "$qc" && grep -q "base_url: http://127.0.0.1:8095/v1" "$qc" && grep -q "^  vision:" "$qc"'
chk "registry features" '[ "$("$B" show "$iid" features.honcho)" = true ] && [ "$("$B" show "$iid" features.voice)" = af_sky ]'
printf '#!/bin/sh\necho text\n' >"$HOME/.local/bin/whisper-stt"; chmod +x "$HOME/.local/bin/whisper-stt"
"$B" create Romeo --no-honcho --voice am_adam --no-vision >/dev/null 2>&1; rid=$("$B" resolve romeo); rc="$HOME/.hermes/profiles/$rid/config.yaml"
chk "CLI flags win: no honcho, voice am_adam + stt, no vision" '! grep -q "provider: .honcho" "$rc" && [ ! -e "$HOME/.hermes/profiles/$rid/honcho.json" ] && grep -q "voice: am_adam" "$rc" && grep -q "command: $HOME/.local/bin/whisper-stt {input_path} {language}" "$rc" && ! grep -q "^auxiliary:" "$rc"'
"$B" features "$rid" --honcho --no-voice --vision >/dev/null 2>&1
chk "bot features toggles (backed up)" 'grep -q "provider: .honcho" "$rc" && ! grep -q "^tts:\|^voice:\|^stt:" "$rc" && grep -q "^auxiliary:" "$rc" && ls "$rc".bak-botcli-* >/dev/null 2>&1 && [ "$("$B" show "$rid" features.voice)" = "" ]'
"$B" features "$rid" --no-vision >/dev/null 2>&1
chk "features: vision off removes only the vision block" '! grep -q "qwen3-vl" "$rc" && grep -q "^model:" "$rc"'
chk "features refused on legacy" '! "$B" features alpha --honcho >/dev/null 2>&1 && "$B" features alpha | grep -q legacy'
"$B" defaults set role writer >/dev/null; "$B" defaults set vision false >/dev/null; "$B" defaults set kokoro_voice bf_emma >/dev/null
chk "defaults file written 600" '[ "$(stat -c %a "$HOME/.config/bots/defaults.toml")" = 600 ] && grep -q "^vision = false" "$HOME/.config/bots/defaults.toml"'
chk "defaults show sources" '"$B" defaults show | grep -q "role .*writer .*(defaults)" && "$B" defaults show | grep -q "honcho .*true .*(template)" && "$B" defaults show | grep -q "personality .*warm .*(built-in)"'
chk "defaults set validates" '! "$B" defaults set role astronaut >/dev/null 2>&1 && ! "$B" defaults set honcho maybe >/dev/null 2>&1 && ! "$B" defaults set bogus 1 >/dev/null 2>&1'
"$B" create Sierra >/dev/null 2>&1; sid=$("$B" resolve sierra); sc="$HOME/.hermes/profiles/$sid/config.yaml"
chk "defaults apply (role writer, no vision, voice bf_emma)" '[ "$("$B" show "$sid" persona.role)" = writer ] && ! grep -q "^auxiliary:" "$sc" && grep -q "voice: bf_emma" "$sc"'
"$B" create Tango --vision --role tutor >/dev/null 2>&1; tid=$("$B" resolve tango)
chk "CLI beats defaults" '[ "$("$B" show "$tid" persona.role)" = tutor ] && grep -q "base_url: http://127.0.0.1:8095/v1" "$HOME/.hermes/profiles/$tid/config.yaml"'
ec="$HOME/.hermes/profiles/$nid/config.yaml"; e0=$(sha256sum <"$ec")
"$B" create Echo >/dev/null 2>&1
chk "finishing an older/cloned bot leaves its voice/vision config alone" '[ "$(sha256sum <"$ec")" = "$e0" ]'

# ---- 0.5.1: additional built-in roles
chk "builtin roles include the 0.5.1 set" 'l=$("$B" role list); echo "$l" | grep -q "pentester .*4 skills" && echo "$l" | grep -q "forensic-analyst .*6 skills" && echo "$l" | grep -q "vciso-compliance .*6 skills" && echo "$l" | grep -q "qa-doc-editor .*6 skills" && echo "$l" | grep -q "software-engineer .*6 skills"'
chk "role titles match the display names" '"$B" role show pentester | grep -q "title: Penetration Tester" && "$B" role show forensic-analyst | grep -q "title: Forensic Analyst" && "$B" role show vciso-compliance | grep -q "title: vCISO, Compliance Auditor" && "$B" role show qa-doc-editor | grep -q "title: QA Analyst, Doc Editor" && "$B" role show software-engineer | grep -q "title: Software Engineer"'
chk "pentester skills are the bundled four" '"$B" role show pentester | grep -q "codebase-inspection systematic-debugging requesting-code-review github"'
chk "comma names are one role, not two" '! "$B" role list | grep -qE "  vciso |  compliance |  qa-analyst |  doc-editor "'
"$B" create "Uniform" --role software-engineer --no-honcho --no-voice --no-vision >/dev/null 2>&1 || no "uniform create exit"
uid=$("$B" resolve uniform)
uwant="blocked-page-recovery codebase-inspection computer-use github hermes-agent requesting-code-review simplify-code systematic-debugging test-driven-development"
chk "software-engineer bot gets baseline + role skills only" '[ "$("$B" skills "$uid" list | sed "s|.*/||" | sort | tr "\n" " " | sed "s/ $//")" = "$uwant" ]'
chk "software-engineer SOUL carries the role blurb" 'grep -q "You are a software engineer" "$HOME/.hermes/profiles/$uid/SOUL.md" && grep -q "Skills on demand" "$HOME/.hermes/profiles/$uid/SOUL.md"'
"$B" create "Victor" --role qa-doc-editor --no-honcho --no-voice --no-vision >/dev/null 2>&1 || no "victor create exit"
vid=$("$B" resolve victor)
chk "qa-doc-editor bot gets dogfood and doc skills" '"$B" skills "$vid" list | grep -q "/dogfood$" && "$B" skills "$vid" list | grep -q "/humanizer$" && "$B" skills "$vid" list | grep -q "/docx$" && ! "$B" skills "$vid" list | grep -q "/github$"'
chk "create refuses unknown role still" '! "$B" create Whiskey --role penetration-tester >/dev/null 2>&1'

# ---- 0.5.1: llm-router endpoints and per-module overrides
# Appearance tests may have rewritten host.toml [image] to a stub ComfyUI URL.
awk '
  /^\[image\]/ {s=1; print; next}
  s && /^\[/ {s=0}
  s && /^url = / {print "url = \"\""; next}
  s && /^kind = / {print "kind = \"openai\""; next}
  {print}
' "$HOME/.config/bots/host.toml" >"$HOME/.config/bots/host.toml.tmp" && mv "$HOME/.config/bots/host.toml.tmp" "$HOME/.config/bots/host.toml"
chk "defaults show lists llm-router chat endpoint" '"$B" defaults show | grep -A1 "^  chat " | grep -q "http://127.0.0.1:8095/v1"'
chk "code default chat is the llm-router (not :8080)" '! "$B" defaults show | grep -q "127.0.0.1:8080"'
"$B" create "Xray" --no-honcho --no-voice --no-vision >/dev/null 2>&1 || no "xray create exit"
xid=$("$B" resolve xray); xc="$HOME/.hermes/profiles/$xid/config.yaml"
chk "new bot chat URL is llm-router :8095" 'grep -q "base_url: http://127.0.0.1:8095/v1" "$xc" && grep -q "default: local" "$xc"'
chk "new bot image URL is sd-server :7860" 'grep -q "base_url: http://127.0.0.1:7860/v1" "$xc"'
chk "endpoints show lists chat and image" '"$B" endpoints "$xid" show | grep -q "chat .*8095/v1" && "$B" endpoints "$xid" show | grep -q "image .*7860/v1"'
"$B" create "Yankee" --vision --no-voice --no-honcho --endpoint vision=http://127.0.0.1:8091/v1,model=qwen3-vl-8b >/dev/null 2>&1 || no "yankee create exit"
yid=$("$B" resolve yankee); yc="$HOME/.hermes/profiles/$yid/config.yaml"
chk "CLI --endpoint vision wins over built-in router" 'grep -q "model: qwen3-vl-8b" "$yc" && grep -q "base_url: http://127.0.0.1:8091/v1" "$yc" && grep -q "base_url: http://127.0.0.1:8095/v1" "$yc"'
"$B" defaults set endpoint_image http://127.0.0.1:8188 >/dev/null
"$B" defaults set endpoint_image_model flux >/dev/null
"$B" create "Zulu" --no-honcho --no-voice --no-vision >/dev/null 2>&1 || no "zulu create exit"
zid=$("$B" resolve zulu)
chk "defaults endpoint_image applies on create" 'grep -q "base_url: http://127.0.0.1:8188" "$HOME/.hermes/profiles/$zid/config.yaml" && grep -q "model: flux" "$HOME/.hermes/profiles/$zid/config.yaml"'
chk "endpoints set updates image and backs up" '"$B" endpoints "$xid" set image http://127.0.0.1:7861/v1,model=sd >/dev/null && grep -q "base_url: http://127.0.0.1:7861/v1" "$xc" && grep -q "model: sd" "$xc" && ls "$xc".bak-botcli-* >/dev/null'
chk "endpoints set chat updates model.base_url" '"$B" endpoints "$xid" set chat http://127.0.0.1:8095/v1,model=local >/dev/null && grep -q "base_url: http://127.0.0.1:8095/v1" "$xc"'
chk "endpoints set refused on legacy" '! "$B" endpoints alpha set chat http://127.0.0.1:8095/v1 >/dev/null 2>&1'
chk "endpoints show on legacy is read-only" '"$B" endpoints alpha show | grep -q "legacy"'
chk "unknown endpoint module refused" '! "$B" create "Nope" --endpoint toaster=http://127.0.0.1:9/v1 >/dev/null 2>&1'
chk "model_base_url remains a chat alias" '"$B" defaults set model_base_url http://127.0.0.1:8095/v1 >/dev/null && "$B" defaults show | grep -q "8095/v1"'

# ---- 0.6.0: full backup/restore .tgz, delete confirmation, legacy refuse
"$B" create "BakBot" --role assistant --presence neutral --no-honcho --no-voice --no-vision >/dev/null 2>&1 || no "bakbot create"
bid=$("$B" resolve bakbot)
bp="$HOME/.hermes/profiles/$bid"
# marker files (never inspect .env contents in checks — only presence and mode)
printf 'secret-do-not-print\n' >"$bp/.env"; chmod 600 "$bp/.env"
mkdir -p "$HOME/bots/$bid/workspace"; echo sandbox-marker >"$HOME/bots/$bid/workspace/marker.txt"
mkdir -p "$HOME/Pictures/$bid"; echo pic-marker >"$HOME/Pictures/$bid/note.txt"
# launcher is created by bot label/create; ensure one exists
[ -x "$HOME/.local/bin/bakbot" ] || printf '#!/bin/sh\nexec hermes -p %s "$@"\n' "$bid" >"$HOME/.local/bin/bakbot" && chmod 755 "$HOME/.local/bin/bakbot"

"$B" backup "$bid" -o "$T/bakbot.tgz" >/dev/null
chk "bakbot tgz mode 600" '[ "$(stat -c %a "$T/bakbot.tgz")" = 600 ]'
chk "bakbot archive lists .env path (no contents in listing)" 'tar -tzf "$T/bakbot.tgz" | grep -q "profile/.env"'
# The check above is awkward: we MAY extract .env for mode/hash in a temp dir, never print it.
stg="$T/bak-stage"; mkdir -p "$stg"; tar -C "$stg" -xzf "$T/bakbot.tgz"
chk "archived .env is mode 600" '[ -f "$stg/profile/.env" ] && [ "$(stat -c %a "$stg/profile/.env")" = 600 ]'
chk "archived .env hash matches live (contents not printed)" '[ "$(sha256sum <"$stg/profile/.env" | awk "{print \$1}")" = "$(sha256sum <"$bp/.env" | awk "{print \$1}")" ]'
chk "archive manifest format" 'grep -q "format = \"bot-cli-backup\"" "$stg/MANIFEST.toml" && grep -q "bot_id = " "$stg/MANIFEST.toml"'
chk "archive includes sandbox and pictures" '[ -f "$stg/sandbox/workspace/marker.txt" ] && [ -f "$stg/pictures/$bid/note.txt" ]'

# checksum failure
cp "$T/bakbot.tgz" "$T/bakbot-bad.tgz"
# flip a byte in the tarball after we also have a staged FILES.tsv we can pack a bad one
printf 'tampered\n' >>"$stg/profile/SOUL.md"
# rebuild a bad tgz from the staged tree without updating FILES.tsv
tar -C "$stg" --owner=0 --group=0 --numeric-owner -czf "$T/bakbot-bad.tgz" .
chk "restore rejects checksum mismatch" '! "$B" restore "$T/bakbot-bad.tgz" >/dev/null 2>&1'

# import/export aliases
"$B" export "$bid" -o "$T/bakbot-alias.tgz" >/dev/null
chk "export -o .tgz aliases backup" '[ -f "$T/bakbot-alias.tgz" ] && [ "$(stat -c %a "$T/bakbot-alias.tgz")" = 600 ]'

# delete --yes (no backup) then restore
"$B" --yes delete "$bid" --no-honcho-data >/dev/null 2>&1
chk "delete --yes removed bakbot" '[ ! -e "$bp" ] && [ ! -f "$HOME/.config/bots/bots.d/$bid.toml" ] && [ ! -e "$HOME/Pictures/$bid/note.txt" ]'
"$B" restore "$T/bakbot.tgz" >/dev/null
chk "round-trip restore bakbot" '[ -d "$HOME/.hermes/profiles/$bid" ] && [ "$("$B" resolve bakbot)" = "$bid" ] && [ "$(stat -c %a "$HOME/.hermes/profiles/$bid/.env")" = 600 ] && [ -f "$HOME/bots/$bid/workspace/marker.txt" ] && [ -f "$HOME/Pictures/$bid/note.txt" ]'

# ID collision
chk "restore collision refused" '! "$B" restore "$T/bakbot.tgz" >/dev/null 2>&1'
"$B" restore "$T/bakbot.tgz" --as "BakTwo" >/dev/null
tid=$("$B" resolve baktwo)
chk "restore --as new name/id" '[ -n "$tid" ] && [ "$tid" != "$bid" ] && [ -d "$HOME/.hermes/profiles/$tid" ] && [ "$("$B" show "$tid" name)" = BakTwo ]'

# interactive backup-then-delete (type name, then b) — BakTwo
printf '%s\n%s\n' "BakTwo" "b" | "$B" delete "$tid" --no-honcho-data >/dev/null 2>&1
chk "interactive backup-then-delete" '[ ! -e "$HOME/.hermes/profiles/$tid" ] && ls "$HOME/bot-backups"/*.tgz >/dev/null 2>&1'

# legacy delete refused
chk "legacy delete refused" '! "$B" --yes delete alpha >/dev/null 2>&1'
# even with --force-legacy, wrong typed name aborts
printf '%s\n' "wrong" | "$B" --force-legacy --yes delete alpha >/dev/null 2>&1 || true
chk "legacy delete still needs typed name" '[ -f "$HOME/.config/bots/bots.d/alpha.toml" ]'

# cleanup throwaway clones (not alpha/legacy, not earlier fixtures if still needed)
"$B" --yes delete "$bid" >/dev/null 2>&1 || true
# BakTwo already deleted

# old directory archive still restorable
mkdir -p "$T/oldarc"
printf '1\t%s\n' "$T/oldarc-target" >"$T/oldarc/MANIFEST.tsv"
echo gone >"$T/oldarc/1.oldarc-target"
"$B" restore "$T/oldarc" >/dev/null
chk "old delete-archive directory still restores" '[ -f "$T/oldarc-target" ]'

exit $fail
