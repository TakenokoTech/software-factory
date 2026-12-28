#!/bin/bash
source "$(dirname "$0")/lib.sh"
want REPO "対象repo（OWNER/REPO）" '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
CI_CHECK=${CI_CHECK:-$(get CI_CHECK)} CI_CHECK=${CI_CHECK:-test}
want CI_CHECK "必須にするCIのjob名" '^[^"\\]+$'
repo=$(get REPO) check=$(get CI_CHECK)
command -v gh >/dev/null || die "ghを入れて、自分のアカウントで gh auth login してください"

branch=$(gh api "repos/$repo" --jq .default_branch)
echo "$(gh api user --jq .login) として $repo の $branch に設定します: 承認1件とCI「$check」を必須化"
echo "既存のbranch protectionは置き換わります。"
if [ "${YES:-}" != 1 ]; then read -rp "続けますか？ [y/N] " a; [ "$a" = y ] || exit 1; fi

gh api -X PUT "repos/$repo/branches/$branch/protection" --input - >/dev/null <<JSON
{
  "required_status_checks": { "strict": true, "contexts": ["$check"] },
  "enforce_admins": true,
  "required_pull_request_reviews": { "required_approving_review_count": 1, "dismiss_stale_reviews": true },
  "restrictions": null
}
JSON
say "設定しました"
