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
  # 1つのtokenが扱えるのは、同じownerのrepoだけ
  [ "$(printf %s "${REPO%%/*}" | tr '[:upper:]' '[:lower:]')" = "$(printf %s "${FORK_REPO%%/*}" | tr '[:upper:]' '[:lower:]')" ] \
    || die "REPO と FORK_REPO は同じownerにしてください"
}

# GitHub Appの秘密鍵。Macのkeychainに保管し、tokenを作るcontainerにだけ渡す
KEY_SERVICE=software-factory-github-app
KEY_ACCOUNT=${COMPOSE_PROJECT_NAME:-software-factory}
load_app_key() {
  if [ -z "${GITHUB_APP_KEY:-}" ] && command -v security >/dev/null; then
    GITHUB_APP_KEY=$(security find-generic-password -s "$KEY_SERVICE" -a "$KEY_ACCOUNT" -w 2>/dev/null | base64 -d) || GITHUB_APP_KEY=
  fi
  [[ "${GITHUB_APP_KEY:-}" == *"PRIVATE KEY"* ]] \
    || die "GitHub Appの秘密鍵を読めません。make login で登録してください（SSHで入った場合は security unlock-keychain が要ることがあります）"
  export GITHUB_APP_KEY
}
try_token() {
  load_app_key
  dc up -d --force-recreate --wait --wait-timeout 60 token || { dc logs --tail 5 token >&2; return 1; }
}
start_token() {
  try_token || {
    die "GitHubのtokenを作れません。GITHUB_APP_ID、秘密鍵、Appのinstall先を確認してください"
  }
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
  # 指定しないとCodexは約26万tokenと見なし、会話を縮めずにOllama側があふれる
  local ctx; ctx=$(get OLLAMA_CONTEXT); ctx=${ctx:-32768}
  # temperatureはCodexから指定できないので、contextと合わせて設定した派生modelを作る（重みは共有される）
  local t; t=$(get OLLAMA_TEMPERATURE); t=${t:-0.3}
  local d="sf-${m//[\/:]/-}"
  printf '{"model":"%s","from":"%s","parameters":{"num_ctx":%s,"temperature":%s},"stream":false}' "$d" "$m" "$ctx" "$t" |
    curl -fsS -m 60 http://localhost:11434/api/create -d @- >/dev/null ||
    die "Ollamaでmodelを作れません。Ollamaが起動していて、ollama pull $m が済んでいるか確認してください"
  m=$d
  printf '%s\n' "model = \"$m\"" "model_context_window = $ctx" 'model_provider = "local"' 'web_search = "disabled"' 'approval_policy = "never"' '' \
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
