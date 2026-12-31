#!/bin/bash
# 本物のMulticaをsourceからbuildして起動し、UIを操作して確認する
set -euo pipefail
skill=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$skill/../../.." && pwd)
set -a; source "$repo/versions.env"; set +a
cache="$repo/.cache/e2e"
src="$cache/multica-src-$MULTICA_VERSION"
export WEB_PORT=13001 API_PORT=18081

for c in docker git go node pnpm curl openssl; do
  command -v "$c" >/dev/null || { echo "$c が必要です" >&2; exit 1; }
done
docker info >/dev/null 2>&1 || { echo "Dockerが動いていません" >&2; exit 1; }
for p in $WEB_PORT $API_PORT; do
  if curl -s --noproxy '*' -o /dev/null "http://localhost:$p"; then echo "port $p が使用中です" >&2; exit 1; fi
done

mkdir -p "$cache"
work=$(mktemp -d "$cache/ui.XXXXXX")
echo "== build（log: ${work}）"
[ -d "$src" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "v$MULTICA_VERSION" https://github.com/multica-ai/multica.git "$src"
(cd "$src/server" && go build -o ../../bin/multica-server ./cmd/server && go build -o ../../bin/multica-migrate ./cmd/migrate)
(cd "$src" && pnpm install --frozen-lockfile && REMOTE_API_URL="http://localhost:$API_PORT" pnpm --filter @multica/web build) >"$work/build.log" 2>&1

# agentのcontainer: 実物のmulticaとcodex、代用のtokenとgit
case $(docker info --format '{{.Architecture}}') in aarch64|arm64) arch=arm64 cpu=arm64 ;; *) arch=amd64 cpu=x64 ;; esac
copy="$work/repo"
mkdir -p "$copy"
(cd "$repo" && git ls-files -co --exclude-standard | tar -cf - -T -) | tar -xf - -C "$copy"
jq="$cache/jq-$arch"
[ -x "$jq" ] || { curl -fsSL -o "$jq" "https://github.com/jqlang/jq/releases/download/jq-1.8.1/jq-linux-$arch"; chmod +x "$jq"; }
cp "$jq" "$copy/agent/jq"
curl -fsSL "https://github.com/multica-ai/multica/releases/download/v$MULTICA_VERSION/multica_linux_$arch.tar.gz" | tar -xz -C "$copy/agent" multica
npm install --silent --prefix "$copy/agent/codex" --os=linux --cpu="$cpu" "@openai/codex@$CODEX_VERSION"
cp "$skill/fake/git" "$skill/fake/github-token" "$copy/agent/"
cp "$skill/fake/ui-agent.Dockerfile" "$copy/agent/Dockerfile"

if [ "$(uname)" = Linux ]; then net='network_mode: host' server=localhost; else net='networks: [default]' server=host.docker.internal; fi
mkdir -p "$copy/.cache"
printf 'services:\n  backend:\n    image: node:24-trixie-slim\n    command: sleep 3600\n    init: true\n' >"$copy/.cache/multica-$MULTICA_VERSION.yml"
cat >"$copy/compose.yml" <<YAML
name: sf-ui
services:
  agent:
    build: ./agent
    image: sf-ui-agent
    init: true
    $net
    environment:
      MULTICA_SERVER_URL: http://$server:$API_PORT
      MULTICA_DAEMON_DEVICE_NAME: ui-check-agent
    volumes: [agent_home:/home/agent, 'github_token:/var/lib/github-token:ro']
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
  token:
    image: sf-ui-agent
    pull_policy: never
    command: ["github-token"]
    init: true
    volumes: [github_token:/var/lib/github-token]
    healthcheck:
      test: ["CMD", "test", "-s", "/var/lib/github-token/pr"]
      interval: 2s
volumes:
  agent_home:
  github_token:
YAML
printf 'WORKSPACE=e2e\nGH_HOST=ghe.example.com\nREPO=e2e/target\nFORK_REPO=e2e/target-ai\nBOT_EMAIL=bot@example.com\nGITHUB_APP_ID=1\n' >"$copy/.env"
export GITHUB_APP_KEY='e2e dummy PRIVATE KEY'

server_pid='' web_pid=''
cleanup() {
  [ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null || true
  [ -z "$web_pid" ] || kill "$web_pid" 2>/dev/null || true
  docker compose -p sf-ui --project-directory "$copy" -f "$copy/compose.yml" down -v >/dev/null 2>&1 || true
  docker rm -f sf-ui-pg >/dev/null 2>&1 || true
  rm -rf "$copy"
}
trap cleanup EXIT

# 前回のimageが再利用されないように、毎回buildする
docker compose -p sf-ui --project-directory "$copy" -f "$copy/compose.yml" build -q agent >"$work/image.log" 2>&1

echo "== 起動"
docker rm -f sf-ui-pg >/dev/null 2>&1 || true
docker run -d --name sf-ui-pg -p 127.0.0.1:55433:5432 -e POSTGRES_USER=multica -e POSTGRES_PASSWORD=ui -e POSTGRES_DB=multica pgvector/pgvector:pg17 >/dev/null
for _ in $(seq 60); do docker exec sf-ui-pg pg_isready -q -h 127.0.0.1 -U multica && break; sleep 1; done
# 関数にすると$!がsubshellになり、serverを止められない
direct=(env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy)
export DATABASE_URL='postgres://multica:ui@127.0.0.1:55433/multica?sslmode=disable'
# serverは全interfaceで待ち受けるので、固定値にしない
JWT_SECRET=$(openssl rand -hex 32)
export JWT_SECRET APP_ENV=production DO_NOT_TRACK=1 MULTICA_VCS_INTEGRATION_ENABLED=false
export ALLOWED_EMAILS=owner@example.com,bot@example.com
export FRONTEND_ORIGIN="http://localhost:$WEB_PORT" MULTICA_APP_URL="http://localhost:$WEB_PORT"
(cd "$src/server" && "$cache/bin/multica-migrate" up) >"$work/migrate.log" 2>&1
cd "$src/server"
PORT=$API_PORT "${direct[@]}" "$cache/bin/multica-server" >"$work/server.log" 2>&1 & server_pid=$!
cd "$src/apps/web"
REMOTE_API_URL="http://localhost:$API_PORT" "${direct[@]}" ./node_modules/.bin/next start -H 127.0.0.1 -p $WEB_PORT >"$work/web.log" 2>&1 & web_pid=$!
cd "$repo"
for _ in $(seq 60); do
  curl -fs --noproxy '*' "http://localhost:$API_PORT/readyz" >/dev/null && curl -fs --noproxy '*' -o /dev/null "http://localhost:$WEB_PORT/login" && break
  sleep 1
done

echo "== UI"
# playwrightがglobalにある環境でも読めるようにする
NODE_PATH="${NODE_PATH:-$(npm root -g)}" "${direct[@]}" node "$skill/ui.js" "$work" "$copy" "$cache/ui-report.html"
