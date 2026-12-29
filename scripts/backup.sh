#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
source "$(dirname "$0")/lib.sh"
umask 077
mkdir -p "$BACKUP_DIR"
out="$BACKUP_DIR/$(date +%Y%m%d-%H%M%S).sql"
db pg_dump -U multica multica > "$out" </dev/null || { rm -f "$out"; die "pg_dumpに失敗しました"; }
grep -q 'database dump complete' <<<"$(tail -n 10 "$out")" || { rm -f "$out"; die "dumpが途中で切れています"; }
gzip "$out"
cp .env backups/env.latest
find "$BACKUP_DIR" -maxdepth 1 -name '*.sql.gz' -mtime +14 -delete
echo "$out.gz"
