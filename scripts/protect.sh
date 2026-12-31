#!/bin/bash
source "$(dirname "$0")/lib.sh"
want_github
CI_CHECK=${CI_CHECK:-$(get CI_CHECK)} CI_CHECK=${CI_CHECK:-test}
want CI_CHECK "必須にするCIのjob名" '^[^"\\]+$'
repo=$REPO fork=$FORK_REPO check=$(get CI_CHECK)
command -v gh >/dev/null || die "ghを入れて、自分のアカウントで gh auth login --hostname $GH_HOST してください"

branch=$(gh api "repos/$repo" --jq .default_branch)

# 足りないファイルを追加するPRを、自分のアカウントで作る。mergeは人が行う
propose_files() {
  local me head=software-factory/protect-setup a url ci=
  me=$(gh api user --jq .login)
  url=$(gh api "repos/$repo/pulls?state=open&head=${repo%%/*}:$head" --jq '.[0].html_url // empty')
  [ -z "$url" ] || die "先にこのPRをmergeして、もう一度 make protect を実行してください: $url"
  gh api "repos/$repo/contents/.github/workflows?ref=$branch" >/dev/null 2>&1 || ci=1

  echo "$repo にCODEOWNERSがありません。次のファイルを追加するPRを作れます。"
  echo "  .github/CODEOWNERS（承認できる人: @${me}）"
  [ -z "$ci" ] || echo "  .github/workflows/$check.yml（CIがないので、必ず成功する仮のjob「${check}」）"
  if [ "${YES:-}" != 1 ]; then read -rp "PRを作りますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

  gh api -X POST "repos/$repo/git/refs" -f ref="refs/heads/$head" \
    -f sha="$(gh api "repos/$repo/git/ref/heads/$branch" --jq .object.sha)" >/dev/null \
    || die "branch $head を作れません。前回の残りがあれば、削除してください"
  add() {
    gh api -X PUT "repos/$repo/contents/$1" -f message="Add $1" -f branch="$head" \
      -f content="$(printf '%s\n' "$2" | base64 | tr -d '\n')" >/dev/null \
      || die "$1 を追加できません。workflowの追加には gh auth refresh -h $GH_HOST -s workflow が要ります。そのあと branch $head を削除して、やり直してください"
  }
  add .github/CODEOWNERS "* @$me"
  body="make protect の準備です。CODEOWNERSの人だけが承認できるようになります。"
  if [ -n "$ci" ]; then
    add ".github/workflows/$check.yml" "name: $check
on: pull_request
permissions: {}
jobs:
  \"$check\":
    runs-on: ubuntu-latest
    steps:
      - run: echo '仮のCIです。本物のテストに置き換えてください'"
    body="$body
**$check.yml は必ず成功する仮のCIです。テストはしていません。本物のテストに置き換えてください。**"
  fi
  url=$(gh api -X POST "repos/$repo/pulls" -f title="make protect の準備" -f head="$head" -f base="$branch" -f body="$body" --jq .html_url)
  echo "作成: $url"
  die "このPRをmergeしてから、もう一度 make protect を実行してください（今は保護がないので、そのままmergeできます）"
}

# CODEOWNERSがないと「code ownerの承認を必須」は何も要求しないので、先に確かめる
found=
for f in .github/CODEOWNERS CODEOWNERS docs/CODEOWNERS; do
  owners=$(gh api "repos/$repo/contents/$f?ref=$branch" -H 'Accept: application/vnd.github.raw' 2>/dev/null) && { found=$f; break; }
done
[ -n "$found" ] || propose_files
printf '%s\n' "$owners" | awk '
  { sub(/#.*/, ""); gsub(/\r/, "") }
  NF == 0 { next }
  NF == 1 { bad = 1 }
  $1 == "*" { all = 1 }
  { for (i = 2; i <= NF; i++) if ($i !~ /^@[A-Za-z0-9-]+$/) bad = 1 }
  END { exit !(all && !bad) }
' || die "$found は、「*」の行があり、すべての行のownerが人の@user名（teamとemailは不可）である必要があります"
[ "$(gh api "repos/$repo/codeowners/errors?ref=$branch" --jq '.errors | length')" = 0 ] \
  || die "$found にGitHubが認識できない行があります（ownerにwrite権限がない場合を含む）"

echo "$(gh api user --jq .login) として $repo の $branch に設定します: code ownerの承認とCI「${check}」を必須化"
echo "既存のbranch protectionは置き換わります。"
[ "$fork" = "$repo" ] || echo "$fork は、ai/ で始まるbranch以外の作成、更新、削除を、admin以外に禁止します。"
if [ "${YES:-}" != 1 ]; then read -rp "続けますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

gh api -X PUT "repos/$repo/branches/$branch/protection" --input - >/dev/null <<JSON
{
  "required_status_checks": { "strict": true, "contexts": ["$check"] },
  "enforce_admins": true,
  "required_pull_request_reviews": {
    "required_approving_review_count": 1, "dismiss_stale_reviews": true,
    "require_code_owner_reviews": true, "require_last_push_approval": true
  },
  "restrictions": null
}
JSON

if [ "$fork" != "$repo" ]; then
  name="software-factory: ai/ only"
  id=$(gh api "repos/$fork/rulesets?includes_parents=false" --jq "[.[] | select(.name == \"$name\")][0].id // empty")
  if [ -n "$id" ]; then set -- PUT "repos/$fork/rulesets/$id"; else set -- POST "repos/$fork/rulesets"; fi
  # actor_id 5 はrepositoryのadmin role
  gh api -X "$1" "$2" --input - >/dev/null <<JSON
{
  "name": "$name", "target": "branch", "enforcement": "active",
  "bypass_actors": [{ "actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always" }],
  "conditions": { "ref_name": { "include": ["~ALL"], "exclude": ["refs/heads/ai/**/*"] } },
  "rules": [{ "type": "creation" }, { "type": "update" }, { "type": "deletion" }]
}
JSON
fi
say "設定しました"
