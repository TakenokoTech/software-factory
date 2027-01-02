#!/bin/bash
source "$(dirname "$0")/lib.sh"

# shellcheck disable=SC2012
f=${FILE:-$(ls "$BACKUP_DIR"/[0-9]*.sql.gz 2>/dev/null | tail -1 || true)}
[ -f "$f" ] || die "backupがありません。FILE=$BACKUP_DIR/日時.sql.gz で指定してください"
gunzip -t "$f" || die "$f が壊れています"

echo "${TARGET:+$(get K8S_CONTEXT) の}DBを $f の内容に置き換えます。それ以降のデータは消えます。"
if [ "${YES:-}" != 1 ]; then read -rp "続けますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

sql() { db psql -q -v ON_ERROR_STOP=1 -U multica -d "$@"; }
if [ "${TARGET:-}" = k8s ]; then
  n=$(kc -n multica get deployment/multica-backend -o 'jsonpath={.spec.replicas}')
  [ "${n:-0}" -gt 0 ] || n=1
  resume() { kc -n multica scale deployment/multica-backend --replicas="$n"; }
  trap resume EXIT
  kc -n multica scale deployment/multica-backend --replicas=0
else
  dc up -d --wait postgres
  agent=$(dc ps -q --status running agent)
  resume() { dc up -d backend frontend ${agent:+agent}; }
  trap resume EXIT
  dc stop agent frontend backend
fi

sql postgres -c 'DROP DATABASE IF EXISTS multica_restore WITH (FORCE)' -c 'CREATE DATABASE multica_restore'
gunzip -c "$f" | sql multica_restore >/dev/null || die "読み込みに失敗しました。DBは変えていません"

umask 077
before="$BACKUP_DIR/pre-restore-$(date +%Y%m%d-%H%M%S).sql.gz"
db pg_dump -U multica multica </dev/null | gzip > "$before" || die "直前のDBを保存できません。DBは変えていません"
sql postgres -c 'DROP DATABASE multica WITH (FORCE)' -c 'ALTER DATABASE multica_restore RENAME TO multica' </dev/null

trap - EXIT
resume
if [ "${TARGET:-}" = k8s ]; then
  kc -n multica rollout status deployment/multica-backend --timeout=5m
else
  wait_ready
fi
say "復元しました。直前の状態は $before にあります"
