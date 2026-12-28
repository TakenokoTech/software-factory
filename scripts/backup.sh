#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
source "$(dirname "$0")/lib.sh"
umask 077
mkdir -p backups
out="backups/$(date +%Y%m%d-%H%M%S).sql"
dc exec -T postgres pg_dump -U multica multica > "$out" </dev/null || { rm -f "$out"; die "pg_dumpに失敗しました"; }
gzip "$out"
cp .env backups/env.latest
find backups -name '*.sql.gz' -mtime +14 -delete
echo "$out.gz"
