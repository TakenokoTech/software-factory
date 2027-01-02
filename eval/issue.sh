#!/bin/bash
# 使い方: eval/run.sh issue <種類> [回数]   Developerに小さなissueを任せて採点する
source "$(dirname "$0")/../scripts/lib.sh"
set +e +u +o pipefail  # 1回の採点の失敗で全体を止めない
export GH_HOST=$(get GH_HOST)
export EVAL_REPO=$(get REPO)
export AGENT_IMAGE=$(docker inspect "$(dc ps -q agent)" --format '{{.Config.Image}}')
[ -n "$EVAL_REPO" ] && [ -n "$AGENT_IMAGE" ] || die ".env の REPO と、起動中のagentが必要です（make start）"
kind=$1 n=${2:-1} label=$(get OLLAMA_MODEL)
case $kind in add|edit|code|fix-qty|fix-slug|fix-leap|fix-avg) ;; *) die "知らない種類: $kind" ;; esac
S=eval/.runs
mkdir -p "$S"
say "$EVAL_REPO にissueとPRを作ります（試験用のrepoで実行してください）"
m() { dc exec -T agent multica --profile container "$@" </dev/null; }
for i in $(seq "$n"); do
  [ "$(df -g /System/Volumes/Data | awk 'NR==2{print $4}')" -ge 10 ] || { echo "diskの空きが10GB未満なので中止"; exit 3; }
  name="f$(date +%H%M%S)"
  before=$(gh pr list -R "$EVAL_REPO" --state all --limit 100 --json number --jq '[.[].number]|max')
  case $kind in
    add) title="$name.txt を追加する"
      body=$(printf '## 目的\nファイルを1つ追加する\n\n## 受け入れ条件\n- repoの直下に %s.txt があり、中身は %s の1行だけ\n- PRが作られている\n\n## 対象外\n- 他のファイルの変更' "$name" "$name") ;;
    edit) title="READMEに $name の行を足す"
      body=$(printf '## 目的\nREADMEに追記する\n\n## 受け入れ条件\n- README.md の末尾に「id: %s」の行が足されている\n- README.md のもとからある行は変わらない\n- PRが作られている\n\n## 対象外\n- 他のファイルの変更' "$name") ;;
    code) title="足し算のscript $name を追加する"
      body=$(printf '## 目的\n2つの整数を足すscriptを追加する\n\n## 受け入れ条件\n- %s/add.sh がある。bash %s/add.sh 2 3 は 5 とだけ表示する\n- %s/test.sh がある。add.shの結果が違えば終了codeが0以外になる\n- .factory/check がある。中身は bash %s/test.sh を実行する1行\n- PRが作られている\n\n## 対象外\n- 他のファイルの変更' "$name" "$name" "$name" "$name") ;;
    fix-qty) title="支払額が数量を反映していない"
      body=$(printf '## 目的\n同じ商品を複数買っても、1個分の金額になる。直す\n\n## 受け入れ条件\n- 100円の商品を3個買うと、支払額は300円になる\n- この不具合を見つけるtestがtestsに足されている\n- PRが作られている\n\n## 対象外\n- 他の動きの変更') ;;
    fix-slug) title="URLの文字列にハイフンが連続する"
      body=$(printf '## 目的\nタイトルに空白が続くと、ハイフンが続いてしまう。直す\n\n## 受け入れ条件\n- 「Hello   World」は hello-world になる\n- この不具合を見つけるtestがtestsに足されている\n- PRが作られている\n\n## 対象外\n- 他の動きの変更') ;;
    fix-leap) title="1900年がうるう年になる"
      body=$(printf '## 目的\nうるう年の判定が正しくない。直す\n\n## 受け入れ条件\n- 1900年はうるう年ではない。2000年と2024年はうるう年\n- この不具合を見つけるtestがtestsに足されている\n- PRが作られている\n\n## 対象外\n- 他の動きの変更') ;;
    fix-avg) title="売上がない日の集計が落ちる"
      body=$(printf '## 目的\n値が1件もないと、平均の計算がエラーになる。直す\n\n## 受け入れ条件\n- 空の一覧の平均は0になる\n- この不具合を見つけるtestがtestsに足されている\n- PRが作られている\n\n## 対象外\n- 他の動きの変更') ;;
  esac
  fact=$(m issue create --title "$title" --status todo --assignee Developer --allow-duplicate --description "$body" --output json | grep -oE 'FACT-[0-9]+' | head -1)
  for _ in $(seq 120); do
    sleep 20
    s=$(m issue runs "$fact" --output json 2>/dev/null | grep -m1 -oE '"status": *"[a-z_]+"' | sed 's/.*: *"//;s/"$//')
    case "$s" in completed|failed|cancelled) break ;; esac
  done
  [ "$s" = completed ] || [ "$s" = failed ] || m issue status "$fact" cancelled >/dev/null
  low=$(echo "$fact" | tr 'A-Z' 'a-z')
  f=$(dc exec -T agent sh -c "ls -t \$(find /home/agent/multica_workspaces_container -path '*/$low-*' -name 'rollout-*.jsonl') | head -1" </dev/null)
  dc exec -T agent cat "$f" </dev/null > "$S/run-$label-$fact.jsonl"
  status=$(m issue get "$fact" --output json | grep -m1 -oE '"status": *"[a-z_]+"' | sed 's/.*: *"//;s/"$//')
  gh pr list -R "$EVAL_REPO" --state all --limit 20 --json number,headRefName,files,body \
    --jq "[.[]|select(.number>$before)]" > "$S/prs.json"
  python3 -I eval/grade.py "$S/run-$label-$fact.jsonl" "$S/prs.json" "$label" "$fact" "$name" "$s" "$status" "$kind" | sed "s/^/$(date +%F)\tissue\t$kind\t/" | tee -a eval/results.tsv
done
