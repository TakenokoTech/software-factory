#!/bin/bash
source "$(dirname "$0")/lib.sh"
ready || die "先に make start を実行してください"
say "agentのimageを用意します"
dc build agent

want WORKSPACE "workspaceのslug" '^[a-z0-9-]+$'
want_github
dc up -d egress  # agentが外へ出る唯一の経路。run --no-depsでは起動しない
# 秘密鍵をkeychainに保存する
save_app_key() {
  local enc
  grep -q 'PRIVATE KEY' "$1" 2>/dev/null || die "秘密鍵のファイルを読めません: $1"
  enc=$(base64 < "$1" | tr -d '\n')
  # securityの1行の上限を超えると、鍵の一部が画面に出る
  [ "${#enc}" -le 3500 ] || die "秘密鍵が大きすぎます。GitHubで作った鍵を指定してください"
  # 引数に出さないように、標準入力でcommandを渡す
  printf 'add-generic-password -U -s %s -a %s -w %s\n' "$KEY_SERVICE" "$KEY_ACCOUNT" "$enc" | security -i >/dev/null 2>&1 \
    || die "keychainに保存できません"
  say "keychainに保存しました。$1 は削除して構いません"
}

# 端末から実行したMacでは、ダイアログで進める。SSHや、入力をpipeした場合は端末で聞く
gui=
if [ -t 0 ] && [ -z "${SSH_CONNECTION:-}" ] && [ -z "${GITHUB_APP_KEY:-}" ] && command -v osascript >/dev/null; then
  gui=1
  source scripts/gui.sh
fi

if [ -n "$gui" ]; then
  register_app
else
  want GITHUB_APP_ID "GitHub AppのApp ID（Client IDでも可）" '^[A-Za-z0-9.]+$'
  # GITHUB_APP_KEY で渡した場合は、keychainに保存しない
  if [ -z "${GITHUB_APP_KEY:-}" ]; then
    command -v security >/dev/null || die "Macのkeychainがないので、秘密鍵は GITHUB_APP_KEY で渡してください"
    read -rp "GitHub Appの秘密鍵（.pem）のpath（登録済みならEnter）: " pem
    if [ -n "$pem" ]; then
      case $pem in "~/"*) pem="$HOME/${pem#??}" ;; esac
      save_app_key "$pem"
    fi
  fi
  load_app_key
fi

# GitHubは、tokenが作れることを確かめてから次へ進む
if [ -n "$gui" ]; then install_app; else start_token; fi

# feed <名前> <開くページ> <command>...
feed() {
  local t name=$1 page=$2
  shift 2
  if [ -n "$gui" ]; then
    open "$page"
    t=$(ask_secret "開いたページで $name を作り、貼り付けてください。") || stop_here
  else
    read -rsp "$name: " t; echo
  fi
  [ -n "$t" ] || die "tokenが空です"
  printf %s "$t" | run_agent "$@"
}

port=$(get FRONTEND_PORT)
echo "Multicaは、機械アカウント（$(get BOT_EMAIL)）のtokenを入力します。"
feed "Multica token (mul_...、機械アカウント $(get BOT_EMAIL) のもの)" \
  "http://localhost:${port:-3000}/$(get WORKSPACE)/settings?tab=tokens" multica --profile container login --token
if [ -n "$(get OLLAMA_MODEL)" ]; then
  say "Ollama（$(get OLLAMA_MODEL)）を使うので、OpenAIの認証は飛ばします"
elif [ "${CODEX_AUTH:-api-key}" = device ]; then
  dc run --rm --no-deps agent codex login --device-auth
else
  feed "OpenAI API key" https://platform.openai.com/api-keys codex login --with-api-key
fi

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
[ -z "$gui" ] || step "登録が終わりました。次は端末で make protect を実行してください。" "閉じる" >/dev/null || true
