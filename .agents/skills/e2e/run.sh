#!/bin/bash
set -euo pipefail
skill=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$skill/../../.." && pwd)
export COMPOSE_PROJECT_NAME=sf-e2e

docker info >/dev/null 2>&1 || { echo "Dockerが動いていません" >&2; exit 1; }
mkdir -p "$repo/.cache/e2e"
work=$(mktemp -d "$repo/.cache/e2e/run.XXXXXX")
cd "$repo"
git ls-files -co --exclude-standard | tar -cf - -T - | tar -xf - -C "$work"
cd "$work"

case $(docker info --format '{{.Architecture}}') in aarch64|arm64) arch=arm64 ;; *) arch=amd64 ;; esac
jq="$repo/.cache/e2e/jq-$arch"
[ -x "$jq" ] || { curl -fsSL -o "$jq" "https://github.com/jqlang/jq/releases/download/jq-1.8.1/jq-linux-$arch"; chmod +x "$jq"; }

cp "$jq" agent/jq
cp "$skill"/fake/multica "$skill"/fake/codex "$skill"/fake/git agent/
cp "$skill/fake/gh" agent/gh
cp "$skill/fake/Dockerfile" agent/Dockerfile
sed -i.bak 's/^CODEX_VERSION=.*/CODEX_VERSION=e2e/' versions.env
docker build -q -t sf-e2e-server:"v$(sed -n 's/^MULTICA_VERSION=//p' versions.env)" -f "$skill/fake/server.Dockerfile" "$skill/fake" >/dev/null
export MULTICA_BACKEND_IMAGE=sf-e2e-server MULTICA_WEB_IMAGE=sf-e2e-server

mkdir -p hostbin && cp "$skill/fake/host-gh" hostbin/gh && chmod +x hostbin/gh
export PATH="$work/hostbin:$PATH"

dc() { docker compose -p sf-e2e --project-directory . -f .cache/multica-*.yml -f compose.yml "$@"; }
cleanup() {
  local rc=$?
  [ "$rc" = 0 ] || dc logs --tail 20 2>/dev/null || true
  dc down -v >/dev/null 2>&1 || true
}
step() { printf '\n== %s\n' "$*"; }
fail() { echo "e2e: NG: $*" >&2; exit 1; }
sql() { dc exec -T postgres psql -tA -U multica -d multica -c "$1"; }

docker compose -p sf-e2e down -v >/dev/null 2>&1 || true
unset JWT_SECRET POSTGRES_PASSWORD
export PORT=18080 FRONTEND_PORT=13000
trap cleanup EXIT

export OWNER_EMAIL=owner@example.com BOT_EMAIL=bot@example.com WORKSPACE=e2e REPO=e2e/target

step start;  ./scripts/start.sh </dev/null
grep -qE '^JWT_SECRET=[0-9a-f]{64}$' .env || fail "JWT_SECRETが生成されていません"
grep -qE '^POSTGRES_PASSWORD=[0-9a-f]{48}$' .env || fail "POSTGRES_PASSWORDが生成されていません"
case $(ls -l .env) in -rw-------*) ;; *) fail ".envを他のuserが読めます" ;; esac
secrets=$(grep -E '^(JWT_SECRET|POSTGRES_PASSWORD)=' .env)
step login;  printf 'mul_e2e\nsk-e2e\nghp_e2e\n' | ./scripts/login.sh
step restart; make -s stop && ./scripts/start.sh </dev/null
[ "$(grep -E '^(JWT_SECRET|POSTGRES_PASSWORD)=' .env)" = "$secrets" ] || fail "再startでsecretが変わりました"
step status; make -s status
dc exec -T agent cat /home/agent/agents/Developer | cmp - agents/Developer.md || fail "agentへの指示が反映されていません"

step "network分離"
dc exec -T agent getent hosts backend >/dev/null || fail "agentからbackendを引けません"
if dc exec -T agent getent hosts postgres >/dev/null; then fail "agentからDBが引けます"; fi

step "backup / restore"
sql "create table e2e(v text); insert into e2e values('before')" >/dev/null
./scripts/backup.sh
cmp -s .env backups/env.latest || fail "env.latestが.envと一致しません"
sql "update e2e set v='after'" >/dev/null
YES=1 ./scripts/restore.sh
[ "$(sql 'select v from e2e')" = before ] || fail "restoreで戻っていません"

step "壊れたdumpを拒否"
sql "update e2e set v='current'" >/dev/null
echo broken > backups/corrupt.sql.gz
echo 'create table x(); syntax error;' | gzip > backups/badsql.sql.gz
for f in corrupt badsql; do
  if FILE=backups/$f.sql.gz YES=1 ./scripts/restore.sh; then fail "$f のdumpを受け付けました"; fi
  [ "$(sql 'select v from e2e')" = current ] || fail "$f のrestoreでDBが変わりました"
done
make -s status >/dev/null || fail "restoreの失敗後にserviceが戻っていません"

step protect
YES=1 ./scripts/protect.sh
for want in '"contexts": \["test"\]' '"required_approving_review_count": 1' '"enforce_admins": true'; do
  grep -q "$want" protection.json || fail "保護の設定にありません: $want"
done

step "停止の検知"
dc stop agent >/dev/null 2>&1
if make -s status >/dev/null 2>&1; then fail "agentが止まってもstatusが成功します"; fi

echo
echo "e2e: OK"
