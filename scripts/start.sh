#!/bin/bash
source "$(dirname "$0")/lib.sh"

if [ "$(uname)" = Darwin ]; then
  # Dockerが動いていなければColimaを用意する。別のDocker（Rancher Desktopなど）を使用中なら入れない
  if ! docker info >/dev/null 2>&1; then
    ctx=$(docker context show 2>/dev/null || true)
    case "$ctx" in
      ''|default|colima*) ;;
      *) die "Docker（context: ${ctx}）を起動してから、もう一度実行してください" ;;
    esac
    if ! command -v docker >/dev/null || ! command -v colima >/dev/null; then
      command -v brew >/dev/null || die "Homebrewを先に入れてください: https://brew.sh"
      say "必要なツールを入れます"; brew bundle --file Brewfile
    fi
  fi
  if command -v brew >/dev/null; then
    mkdir -p ~/.docker/cli-plugins
    for p in compose buildx; do
      src="$(brew --prefix)/lib/docker/cli-plugins/docker-$p"
      if ! docker "$p" version >/dev/null 2>&1 && [ -e "$src" ]; then
        ln -sfn "$src" ~/.docker/cli-plugins/
      fi
    done
  fi
fi
docker compose version >/dev/null 2>&1 || die "docker composeが使えません"

new_env=
if [ ! -f .env ]; then
  new_env=1
  (umask 077; : > .env)
  put JWT_SECRET "$(openssl rand -hex 32)"
  put POSTGRES_PASSWORD "$(openssl rand -hex 24)"
fi
mail='^[^@, ]+@[^@, ]+$'
want OWNER_EMAIL "自分のメールアドレス" "$mail"
want BOT_EMAIL "機械アカウントのメールアドレス" "$mail"
[ -z "${OLLAMA_MODEL:-}" ] || put OLLAMA_MODEL "$OLLAMA_MODEL"
[ -z "${OLLAMA_CONTEXT:-}" ] || put OLLAMA_CONTEXT "$OLLAMA_CONTEXT"
[ -z "${OLLAMA_TEMPERATURE:-}" ] || put OLLAMA_TEMPERATURE "$OLLAMA_TEMPERATURE"
t=$(get OLLAMA_TEMPERATURE)
[[ "$t" =~ ^([0-9]+(\.[0-9]+)?)?$ ]] || die "OLLAMA_TEMPERATURE は数字で指定してください: $t"
c=$(get OLLAMA_CONTEXT)
[[ "$c" =~ ^[0-9]*$ ]] || die "OLLAMA_CONTEXT は数字で指定してください: $c"
m=$(get OLLAMA_MODEL)
[[ "$m" =~ ^[A-Za-z0-9_./:-]*$ ]] || die "OLLAMA_MODEL の形式が違います: $m"
[[ "$m" != *cloud* ]] || die "cloudのmodelはコードが外部に送られるので使えません: $m"

if ! docker info >/dev/null 2>&1; then
  command -v colima >/dev/null || die "Dockerが起動していません"
  say "ColimaのVMを起動します"
  cpu=$(get COLIMA_CPU) mem=$(get COLIMA_MEMORY) disk=$(get COLIMA_DISK)
  colima start --cpu "${cpu:-4}" --memory "${mem:-8}" --disk "${disk:-100}" --mount "$PWD/agent"
fi

if [ -n "$new_env" ] && docker volume inspect "${COMPOSE_PROJECT_NAME:-software-factory}_pgdata" >/dev/null 2>&1; then
  rm .env
  die "DBは残っていますが .env がありません。backups/env.latest を .env に戻してください"
fi

if [ ! -f "$BASE" ]; then
  mkdir -p .cache
  curl -fsSL -o "$BASE.tmp" \
    "https://raw.githubusercontent.com/multica-ai/multica/v$MULTICA_VERSION/docker-compose.selfhost.yml"
  echo "$MULTICA_COMPOSE_SHA256  $BASE.tmp" | shasum -a 256 -c - >/dev/null \
    || die "取得したCompose定義のhashが versions.env と一致しません"
  mv "$BASE.tmp" "$BASE"
fi

mkdir -p backups && chmod 700 backups

say "serverを起動します"
# 以前の版のnetworkは外に出られる。containerがつながったままだと作り直せないので、先に外す（dataはvolumeに残る）
if [ "$(docker network inspect "${COMPOSE_PROJECT_NAME:-software-factory}_agents" --format '{{.Internal}}' 2>/dev/null)" = false ]; then
  dc rm -sf agent backend
fi
dc up -d postgres backend frontend
wait_ready

say "agentのimageを用意します"
dc build agent
dc up -d egress
codex_config

if run_agent bash -c 'test -f ~/.provisioned' </dev/null 2>/dev/null; then
  [ -n "$(get GITHUB_APP_ID)" ] || die "GitHub Appの登録がまだです。make login を実行してください"
  want_github
  start_token
  dc up -d agent
  ./scripts/agents.sh
  say "起動しました: http://localhost:3000"
else
  say "serverが起動しました。次の2つを行ってください"
  cat <<MSG
  1. http://localhost:3000 で $(get OWNER_EMAIL) としてログインし、workspaceを作って
     $(get BOT_EMAIL) を member で招待する（確認コードは make logs の "Verification code" の行）
  2. make login
MSG
fi
