#!/bin/bash
source "$(dirname "$0")/lib.sh"
ready || die "先に make start を実行してください"

want WORKSPACE "workspaceのslug" '^[a-z0-9-]+$'
want_github
want GITHUB_APP_ID "GitHub AppのApp ID（Client IDでも可）" '^[A-Za-z0-9.]+$'

# 秘密鍵。GITHUB_APP_KEY で渡した場合は、keychainに保存しない
if [ -z "${GITHUB_APP_KEY:-}" ]; then
  command -v security >/dev/null || die "Macのkeychainがないので、秘密鍵は GITHUB_APP_KEY で渡してください"
  read -rp "GitHub Appの秘密鍵（.pem）のpath（登録済みならEnter）: " pem
  if [ -n "$pem" ]; then
    case $pem in "~/"*) pem="$HOME/${pem#??}" ;; esac
    grep -q 'PRIVATE KEY' "$pem" 2>/dev/null || die "秘密鍵のファイルを読めません: $pem"
    enc=$(base64 < "$pem" | tr -d '\n')
    # securityの1行の上限を超えると、鍵の一部が画面に出る
    [ "${#enc}" -le 3500 ] || die "秘密鍵が大きすぎます。GitHubで作った鍵を指定してください"
    # 引数に出さないように、標準入力でcommandを渡す
    printf 'add-generic-password -U -s %s -a %s -w %s\n' "$KEY_SERVICE" "$KEY_ACCOUNT" "$enc" | security -i >/dev/null 2>&1 \
      || die "keychainに保存できません"
    say "keychainに保存しました。$pem は削除して構いません"
  fi
fi
load_app_key

feed() {
  local t
  read -rsp "$1: " t; echo; shift
  [ -n "$t" ] || die "tokenが空です"
  printf %s "$t" | run_agent "$@"
}

echo "Multicaは、機械アカウント（$(get BOT_EMAIL)）のtokenを入力します。"
feed "Multica token (mul_...)" multica --profile container login --token
if [ -n "$(get OLLAMA_MODEL)" ]; then
  say "Ollama（$(get OLLAMA_MODEL)）を使うので、OpenAIの認証は飛ばします"
elif [ "${CODEX_AUTH:-api-key}" = device ]; then
  dc run --rm --no-deps agent codex login --device-auth
else
  feed "OpenAI API key" codex login --with-api-key
fi
start_token

run_agent bash -euc '
  multica --profile container workspace switch "$1"
  rm -f ~/.config/gh/hosts.yml  # 以前の方式で登録したGitHubのtoken
  git config --global --replace-all "credential.https://$4.helper" ""
  git config --global --add "credential.https://$4.helper" factory
  git config --global "credential.https://$4.useHttpPath" true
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
