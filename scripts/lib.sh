# shellcheck shell=bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PATH="$PATH:$HOME/.rd/bin"  # Rancher Desktopのdocker。cronのPATHには含まれない
set -a; source versions.env; set +a
export MULTICA_IMAGE_TAG="v$MULTICA_VERSION"
BASE=".cache/multica-$MULTICA_VERSION.yml"

say() { printf '\033[1m%s\033[0m\n' "$*"; }
die() { printf 'エラー: %s\n' "$*" >&2; exit 1; }

dc() { docker compose --project-directory . -f "$BASE" -f compose.yml "$@"; }
run_agent() { dc run --rm --no-deps -T agent "$@"; }

get() { [ -f .env ] || return 0; sed -n "s/^$1=//p" .env | tail -1; }
put() {
  local tmp; tmp=$(umask 077; mktemp .env.XXXXXX)
  K=$1 V=$2 awk 'index($0, ENVIRON["K"] "=") == 1 { print ENVIRON["K"] "=" ENVIRON["V"]; f=1; next } { print }
    END { if (!f) print ENVIRON["K"] "=" ENVIRON["V"] }' .env > "$tmp"
  mv "$tmp" .env
}
# 環境変数 → .env → 入力 の順に値を決め、.env に残す
want() {
  local v="${!1:-}"
  [ -n "$v" ] || v=$(get "$1")
  if [ -z "$v" ]; then
    [ -t 0 ] || die "$1 が未設定です。$1=... を付けて実行してください"
    read -rp "$2: " v
  fi
  [[ "$v" =~ $3 ]] || die "$1 の形式が違います: $v"
  put "$1" "$v"
}

want_github() {
  want GH_HOST "GitHubのhost（例: ghe.example.com）" '^[A-Za-z0-9.-]+$'
  want REPO "人間レビュー向けrepo（OWNER/REPO）" '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
  want FORK_REPO "AI操作向けfork（OWNER/REPO。分けないならREPOと同じ値）" '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
  GH_HOST=$(get GH_HOST) REPO=$(get REPO) FORK_REPO=$(get FORK_REPO)
  export GH_HOST
}

# TARGET=k8s のとき、cluster側のDBとagentを扱う
kc() { kubectl --context "$(get K8S_CONTEXT)" "$@"; }
BACKUP_DIR=backups
if [ "${TARGET:-}" = k8s ]; then
  BACKUP_DIR=backups/k8s
  [ -n "$(get K8S_CONTEXT)" ] || die ".env に K8S_CONTEXT がありません。先に make k8s-deploy を実行してください"
fi
db() {
  if [ "${TARGET:-}" = k8s ]; then kc -n multica exec -i deployment/multica-postgres -- "$@"
  else dc exec -T postgres "$@"; fi
}

in_agent() {
  if [ "${TARGET:-}" = k8s ]; then kc -n multica-agents exec -i agent-dev-0 -c agent -- "$@"
  else dc exec -T agent "$@"; fi
}

# .envにOLLAMA_MODELがあれば、agentのCodexをMacのOllamaに向ける
codex_config() {
  local m; m=$(get OLLAMA_MODEL)
  [ -n "$m" ] || return 0
  printf '%s\n' "model = \"$m\"" 'model_provider = "local"' 'web_search = "disabled"' '' \
    '[model_providers.local]' 'name = "Ollama"' \
    'base_url = "http://host.docker.internal:11434/v1"' 'wire_api = "responses"' '' \
    '[analytics]' 'enabled = false' '' '[otel]' 'metrics_exporter = "none"' |
    run_agent sh -c 'mkdir -p "$HOME/.codex" && cat > "$HOME/.codex/config.toml"'
}

ready() { curl -fsS -m 5 "http://localhost:$(p=${PORT:-$(get PORT)}; echo "${p:-8080}")/readyz" >/dev/null 2>&1; }
wait_ready() {
  local i
  for i in $(seq 60); do ready && return; sleep 2; done
  dc logs --tail 30 backend >&2; die "serverが起動しません"
}
