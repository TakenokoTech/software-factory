#!/bin/bash
source "$(dirname "$0")/lib.sh"
ready || die "先に make start を実行してください"

want WORKSPACE "workspaceのslug" '^[a-z0-9-]+$'
want_github

feed() {
  local t
  read -rsp "$1: " t; echo; shift
  [ -n "$t" ] || die "tokenが空です"
  printf %s "$t" | run_agent "$@"
}

echo "機械アカウント（$(get BOT_EMAIL)）のtokenを入力します。自分のtokenは使わないでください。"
feed "Multica token (mul_...)" multica --profile container login --token
if [ -n "$(get OLLAMA_MODEL)" ]; then
  say "Ollama（$(get OLLAMA_MODEL)）を使うので、OpenAIの認証は飛ばします"
elif [ "${CODEX_AUTH:-api-key}" = device ]; then
  dc run --rm --no-deps agent codex login --device-auth
else
  feed "OpenAI API key" codex login --with-api-key
fi
feed "GitHub token（${GH_HOST}）" gh auth login --hostname "$GH_HOST" \
  --git-protocol https --with-token --insecure-storage

run_agent bash -euc '
  multica --profile container workspace switch "$1"
  gh auth setup-git --hostname "$4"
  git config --global user.name factory-bot
  git config --global user.email "$3"
  git config --global factory.host "$4"
  git config --global factory.repo "$2"
  git config --global factory.fork "$5"
  git ls-remote "https://$4/$2.git" HEAD >/dev/null
  git ls-remote "https://$4/$5.git" HEAD >/dev/null
  touch ~/.provisioned
' _ "$(get WORKSPACE)" "$REPO" "$(get BOT_EMAIL)" "$GH_HOST" "$FORK_REPO" </dev/null

dc up -d --force-recreate agent
./scripts/agents.sh
say "次は make protect です"
