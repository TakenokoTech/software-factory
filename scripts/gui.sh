# shellcheck shell=bash
# make login をMacのダイアログで1つずつ進める。login.shから読み込む

osa() { local s=$1; shift; osascript -e 'on run argv' -e 'tell me to activate' -e "$s" -e 'end run' "$@" 2>/dev/null; }
# step <本文> <ボタン>... 「中止」は常に付く。押されたボタンの名前を返す
step() {
  local text=$1 b='"中止"' last
  shift
  for last in "$@"; do b="$b, \"$last\""; done
  osa "button returned of (display dialog (item 1 of argv) with title \"software-factory\" buttons {$b} default button \"$last\" cancel button \"中止\")" "$text"
}
ask() { osa 'text returned of (display dialog (item 1 of argv) with title "software-factory" default answer "" buttons {"中止", "次へ"} default button "次へ" cancel button "中止")' "$1"; }
ask_secret() { osa 'text returned of (display dialog (item 1 of argv) with title "software-factory" default answer "" buttons {"中止", "次へ"} default button "次へ" cancel button "中止" with hidden answer)' "$1"; }
pick_pem() { osa 'POSIX path of (choose file with prompt (item 1 of argv) default location (path to downloads folder))' "$1"; }
stop_here() { die "中止しました。もう一度 make login を実行すると、最初から進めます"; }

# Appの作成、App ID、秘密鍵。App IDと鍵が正しいと確認できたら、app_url にAppのURLを入れる
register_app() {
  local owner=${REPO%%/*} query base b id pem
  app_url=
  if [ -n "$(get GITHUB_APP_ID)" ] && (load_app_key) >/dev/null 2>&1; then
    b=$(step "登録済みのGitHub App（App ID: $(get GITHUB_APP_ID)）を使いますか？" "登録し直す" "そのまま使う") || stop_here
    [ "$b" = "登録し直す" ] || return 0
  fi

  b=$(step "1/4 GitHub Appを作ります。

次に開くページは、権限などが入力済みです。一番下の「Create GitHub App」を押してください。名前が使われていると言われたら、変えてください。作成済みの場合は、開いたページは閉じて、そのAppの設定画面を開いてください。

${owner} は個人のアカウントですか、organizationですか？" "organization" "個人") || stop_here
  base="https://$GH_HOST/settings/apps/new"
  [ "$b" != organization ] || base="https://$GH_HOST/organizations/$owner/settings/apps/new"
  query="name=software-factory-bot-$(openssl rand -hex 2)&url=https://$GH_HOST/$REPO&public=false&webhook_active=false&contents=write&pull_requests=write"
  open "$base?$query"

  while :; do
    id=$(ask "2/4 Appの設定画面の上のほうにある「App ID」の数字を入れてください。") || stop_here
    [[ "$id" =~ ^[A-Za-z0-9.]+$ ]] && break
    step "App IDの形式が違います。" "入れ直す" >/dev/null || stop_here
  done
  put GITHUB_APP_ID "$id"

  step "3/4 同じ画面の下のほうにある「Generate a private key」を押してください。
.pemファイルがdownloadされます。

downloadできたら「ファイルを選ぶ」を押してください。" "ファイルを選ぶ" >/dev/null || stop_here
  pem=$(pick_pem "downloadした .pem ファイルを選んでください") || stop_here
  save_app_key "$pem"
  load_app_key

  app_url=$(dc run --rm --no-deps -T token github-token --app-url </dev/null) \
    || die "GitHub Appを確認できません。App IDと、そのAppの秘密鍵かを確かめて、make login をやり直してください"
}

# Appをrepoに入れて、tokenが作れることを確かめる
install_app() {
  if [ -n "$app_url" ]; then
    local repos=$REPO
    [ "$REPO" = "$FORK_REPO" ] || repos="$REPO と $FORK_REPO"
    step "4/4 Appをrepoに入れます。

次に開くページで「Only select repositories」を選び、$repos だけを選んで「Install」を押してください。" "ページを開く" >/dev/null || stop_here
    open "$app_url/installations/new"
    step "Installできたら「次へ」を押してください。" "次へ" >/dev/null || stop_here
  fi
  until try_token; do
    step "GitHubのtokenを作れません。Appが対象のrepoに入っているかを確かめてください。" "もう一度" >/dev/null || stop_here
  done
}
