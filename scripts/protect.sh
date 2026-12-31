#!/bin/bash
source "$(dirname "$0")/lib.sh"
want_github
CI_CHECK=${CI_CHECK:-$(get CI_CHECK)} CI_CHECK=${CI_CHECK:-test}
want CI_CHECK "必須にするCIのjob名" '^[^"\\]+$'
want BOT_GITHUB "機械アカウントのGitHubのuser名" '^[A-Za-z0-9-]+$'
repo=$REPO fork=$FORK_REPO check=$(get CI_CHECK) bot=$(get BOT_GITHUB)
command -v gh >/dev/null || die "ghを入れて、自分のアカウントで gh auth login --hostname $GH_HOST してください"

branch=$(gh api "repos/$repo" --jq .default_branch)

# CODEOWNERSがないと「code ownerの承認を必須」は何も要求しないので、先に確かめる
found=
for f in .github/CODEOWNERS CODEOWNERS docs/CODEOWNERS; do
  owners=$(gh api "repos/$repo/contents/$f?ref=$branch" -H 'Accept: application/vnd.github.raw' 2>/dev/null) && { found=$f; break; }
done
[ -n "$found" ] || die "$repo の $branch にCODEOWNERSがありません。.github/CODEOWNERS に「* @人のuser名」を足してmergeしてください"
printf '%s\n' "$owners" | awk -v bot="@$bot" '
  { sub(/#.*/, ""); gsub(/\r/, "") }
  NF == 0 { next }
  NF == 1 { bad = 1 }
  $1 == "*" { all = 1 }
  { for (i = 2; i <= NF; i++) if ($i !~ /^@[A-Za-z0-9-]+$/ || tolower($i) == tolower(bot)) bad = 1 }
  END { exit !(all && !bad) }
' || die "$found は、「*」の行があり、すべての行のownerが人の@user名（teamとemailは不可、$bot は不可）である必要があります"
[ "$(gh api "repos/$repo/codeowners/errors?ref=$branch" --jq '.errors | length')" = 0 ] \
  || die "$found にGitHubが認識できない行があります（ownerにwrite権限がない場合を含む）"
if [ "$fork" != "$repo" ]; then
  role() { gh api "repos/$1/collaborators/$bot/permission" --jq .permission; }
  [ "$(role "$repo")" = read ] || die "$repo での $bot の権限をReadにしてください（Writeだと、レビューを通さない経路ができます）"
  [ "$(role "$fork")" = write ] || die "$fork での $bot の権限をWriteにしてください（Adminだと、rulesetを変えられます）"
fi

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
