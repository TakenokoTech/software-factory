#!/bin/bash
source "$(dirname "$0")/lib.sh"
ready || die "先に make start を実行してください"

want WORKSPACE "workspaceのslug" '^[a-z0-9-]+$'
want REPO "対象repo（OWNER/REPO）" '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'

feed() {
  local t
  read -rsp "$1: " t; echo; shift
  [ -n "$t" ] || die "tokenが空です"
  printf %s "$t" | run_agent "$@"
}

echo "機械アカウント（$(get BOT_EMAIL)）のtokenを入力します。自分のtokenは使わないでください。"
feed "Multica token (mul_...)" multica --profile container login --token
if [ "${CODEX_AUTH:-api-key}" = device ]; then
  dc run --rm --no-deps agent codex login --device-auth
else
  feed "OpenAI API key" codex login --with-api-key
fi
feed "GitHub fine-grained token" gh auth login --hostname github.com \
  --git-protocol https --with-token --insecure-storage

run_agent bash -euc '
  multica --profile container workspace switch "$1"
  gh auth setup-git
  git config --global user.name factory-bot
  git config --global user.email "$3"
  git ls-remote "https://github.com/$2.git" HEAD >/dev/null
  touch ~/.provisioned
' _ "$(get WORKSPACE)" "$(get REPO)" "$(get BOT_EMAIL)" </dev/null

dc up -d --force-recreate agent
./scripts/agents.sh
say "次は make protect です"
