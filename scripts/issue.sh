#!/bin/bash
# 下書きをMulticaのissueにする。1行目の「# 」がタイトル、残りが本文
source "$(dirname "$0")/lib.sh"

f=${FILE:-}
[ -f "$f" ] || die "FILE=下書き.md で指定してください"
# 端末の制御文字があると、画面の表示と実際の本文を違えられる
[ "$(LC_ALL=C tr -d '\000-\010\013-\037\177' < "$f" | wc -c)" -eq "$(wc -c < "$f")" ] || die "$f に制御文字があります"
title=$(sed -n '1s/^# *//p' "$f")
[ -n "$title" ] || die "1行目を「# タイトル」にしてください"
body=$(sed 1d "$f")
[ -n "${body//[[:space:]]/}" ] || die "本文がありません"

printf '%s\n\n' "$title"; printf '%s\n' "$body"
say "この内容が、そのままagentへの指示になります。"
if [ "${YES:-}" != 1 ]; then read -rp "issueを作りますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

# backlogで担当なしなら、人が動かすまでagentは始めない
out=$(printf '%s\n' "$body" | in_agent multica --profile container issue create \
  --title "$title" --status backlog --description-stdin --output json) || die "issueを作れませんでした"
say "作成: $(printf %s "$out" | in_agent jq -r .identifier)（backlog、担当なし）"
