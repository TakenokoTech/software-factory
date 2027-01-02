#!/bin/bash
source "$(dirname "$0")/lib.sh"
m() { in_agent multica --profile container "$@"; }

say "agentがonlineになるのを待ちます"
rt=
for _ in $(seq 60); do
  rt=$(m runtime list --output json </dev/null 2>/dev/null \
    | in_agent jq -r '[.[] | select(.provider == "codex" and .status == "online")][0].id // empty' || true)
  [ -n "$rt" ] && break; sleep 2
done
[ -n "$rt" ] || { die "agentがonlineになりません"; }

have=$(m agent list --output json </dev/null)
for f in agents/*.md; do
  name=$(basename "$f" .md)
  id=$(printf %s "$have" | in_agent jq -r --arg n "$name" '[.[] | select(.name == $n)][0].id // empty')
  if [ -n "$id" ]; then
    in_agent bash -euc 'cat > /tmp/i.md; multica --profile container agent update "$1" --instructions-file /tmp/i.md >/dev/null' _ "$id" < "$f"
    echo "更新: $name"
  else
    in_agent bash -euc 'cat > /tmp/i.md; multica --profile container agent create --name "$1" --runtime-id "$2" \
      --public-to-workspace --permission-mode public_to --max-concurrent-tasks 1 --instructions-file /tmp/i.md >/dev/null' _ "$name" "$rt" < "$f"
    echo "作成: $name"
  fi
done

# local modelはMulticaの長い指示に埋もれるので、Developerの指示を最小限にする（compose.ymlのflagと組で効く）
dev=$(m agent list --output json </dev/null | in_agent jq -c '[.[] | select(.name == "Developer")][0] // empty')
id=$(printf %s "$dev" | in_agent jq -r '.id // empty')
brief=$(printf %s "$dev" | in_agent jq -r '.runtime_config.runtime_brief // empty')
want_brief=
[ -z "$(get OLLAMA_MODEL)" ] || want_brief=minimal
if [ -n "$id" ] && [ "$brief" != "$want_brief" ]; then
  config='{}'
  [ -z "$want_brief" ] || config='{"runtime_brief":"minimal"}'
  m agent update "$id" --runtime-config "$config" </dev/null >/dev/null
  echo "Developerの指示: ${want_brief:-標準}"
fi
