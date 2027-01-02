#!/bin/bash
set -euo pipefail
skill=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$skill/../../.." && pwd)
export COMPOSE_PROJECT_NAME=sf-e2e

# 出力をlogに残し、成否にかかわらずreportを作る
if [ -z "${E2E_INNER:-}" ]; then
  mkdir -p "$repo/.cache/e2e"
  rc=0
  E2E_INNER=1 bash "$0" 2>&1 | tee "$repo/.cache/e2e/run.log" || rc=$?
  if command -v node >/dev/null; then
    node "$skill/report.js" "$repo/.cache/e2e/run.log" "$repo/.cache/e2e/report.html" "$rc" "$(git -C "$repo" rev-parse --short HEAD)" \
      || echo "reportを作れませんでした" >&2
  else
    echo "nodeがないのでreportは作りません" >&2
  fi
  exit "$rc"
fi

docker info >/dev/null 2>&1 || { echo "Dockerが動いていません" >&2; exit 1; }
mkdir -p "$repo/.cache/e2e"
work=$(mktemp -d "$repo/.cache/e2e/run.XXXXXX")
cd "$repo"
git ls-files -co --exclude-standard | tar -cf - -T - | tar -xf - -C "$work"
cd "$work"

case $(docker info --format '{{.Architecture}}') in aarch64|arm64) arch=arm64 ;; *) arch=amd64 ;; esac
jq="$repo/.cache/e2e/jq-$arch"
[ -x "$jq" ] || { curl -fsSL -o "$jq" "https://github.com/jqlang/jq/releases/download/jq-1.8.1/jq-linux-$arch"; chmod +x "$jq"; }

cp "$jq" agent/jq
mkdir -p .cache && cp agent/github-token .cache/e2e-real-github-token
cp "$skill"/fake/multica "$skill"/fake/codex "$skill"/fake/git "$skill"/fake/github-token agent/
cp "$skill/fake/Dockerfile" agent/Dockerfile
sed -i.bak 's/^CODEX_VERSION=.*/CODEX_VERSION=e2e/' versions.env
docker build -q -t sf-e2e-server:"v$(sed -n 's/^MULTICA_VERSION=//p' versions.env)" -f "$skill/fake/server.Dockerfile" "$skill/fake" >/dev/null
export MULTICA_BACKEND_IMAGE=sf-e2e-server MULTICA_WEB_IMAGE=sf-e2e-server

mkdir -p hostbin && cp "$skill/fake/host-gh" hostbin/gh && chmod +x hostbin/gh
export PATH="$work/hostbin:$PATH"

dc() { docker compose -p sf-e2e --project-directory . -f .cache/multica-*.yml -f compose.yml "$@"; }
cleanup() {
  local rc=$?
  [ "$rc" = 0 ] || dc logs --tail 20 2>/dev/null || true
  dc down -v >/dev/null 2>&1 || true
}
ok() { echo "  ✓ $*"; }
step() { printf '\n== %s\n' "$*"; }
fail() { echo "e2e: NG: $*" >&2; exit 1; }
sql() { dc exec -T postgres psql -tA -U multica -d multica -c "$1"; }

docker compose -p sf-e2e down -v >/dev/null 2>&1 || true
unset JWT_SECRET POSTGRES_PASSWORD
export PORT=18080 FRONTEND_PORT=13000
trap cleanup EXIT
step "準備"; ok "代用のimageと .cache/e2e/ の作業用copyを用意"

export OWNER_EMAIL=owner@example.com BOT_EMAIL=bot@example.com WORKSPACE=e2e GH_HOST=ghe.example.com REPO=e2e/target FORK_REPO=e2e/target-ai
export GITHUB_APP_ID=1 GITHUB_APP_KEY='e2e dummy PRIVATE KEY'

step start;  ./scripts/start.sh </dev/null
grep -qE '^JWT_SECRET=[0-9a-f]{64}$' .env || fail "JWT_SECRETが生成されていません"
ok "JWT_SECRETを生成（hex 64桁）"
grep -qE '^POSTGRES_PASSWORD=[0-9a-f]{48}$' .env || fail "POSTGRES_PASSWORDが生成されていません"
ok "POSTGRES_PASSWORDを生成（hex 48桁）"
case $(ls -l .env) in -rw-------*) ;; *) fail ".envを他のuserが読めます" ;; esac
ok ".envは本人だけが読める"
secrets=$(grep -E '^(JWT_SECRET|POSTGRES_PASSWORD)=' .env)
step login;  printf 'mul_e2e\nsk-e2e\n' | ./scripts/login.sh
ok "偽のtoken 2つを標準入力で登録し、GitHubのtokenを作るcontainerを起動"
step restart; make -s stop && ./scripts/start.sh </dev/null
[ "$(grep -E '^(JWT_SECRET|POSTGRES_PASSWORD)=' .env)" = "$secrets" ] || fail "再startでsecretが変わりました"
ok "再startしてもsecretは同じ"
step status; make -s status
ok "serverとagentが稼働"
dc exec -T agent cat /home/agent/agents/Developer | cmp - agents/Developer.md || fail "agentへの指示が反映されていません"
ok "agentへの指示が agents/Developer.md と一致"

step "GitHub Appの鍵とtoken"
[ "$(dc exec -T agent cat /var/lib/github-token/pr)" = fake-pr ] || fail "agentがtokenを読めません"
ok "agentはtokenを読める"
if dc exec -T agent sh -c 'echo x > /var/lib/github-token/pr' 2>/dev/null; then fail "agentがtokenを書き換えられます"; fi
ok "agentはtokenを書き換えられない"
if dc exec -T agent sh -c 'test -e /run/secrets/github_app_key || env | grep -q "PRIVATE KEY"'; then fail "agentに秘密鍵が渡っています"; fi
ok "agentに秘密鍵は渡らない"
docker run --rm -v "$work:/src:ro" node:24-trixie-slim node /src/.agents/skills/e2e/fake/github-api-test.js /src/.cache/e2e-real-github-token \
  || fail "github-tokenが想定どおりに動きません"
ok "実物の github-token が、鍵で署名してrepoごとに権限を分けたtokenを要求する（GitHub APIは代用品）"

step "network分離"
dc exec -T agent getent hosts backend >/dev/null || fail "agentからbackendを引けません"
ok "agentから backend を引ける"
if dc exec -T agent getent hosts postgres >/dev/null; then fail "agentからDBが引けます"; fi
ok "agentから postgres は引けない"
# 直接はどこにも出られず、中継は許可した相手だけを通す（許可の確認は、外に出ないように拒否側だけを見る）
try() { dc exec -T agent node -e "$1" </dev/null; }
direct='require("net").connect({host:"1.1.1.1",port:443,timeout:3000}).on("connect",()=>process.exit(0)).on("error",()=>process.exit(1)).on("timeout",()=>process.exit(1))'
if try "$direct"; then fail "agentから外へ直接出られます"; fi
ok "agentから外へは直接出られない"
for t in example.com:443 github.com.example.com:443 ghe.example.com:22 169.254.169.254:80; do
  status=$(try "require('http').request({host:'egress',port:3128,method:'CONNECT',path:'$t'}).on('connect',r=>{console.log(r.statusCode);process.exit(0)}).on('error',()=>process.exit(1)).end()")
  [ "$status" = 403 ] || fail "中継が $t を通します: $status"
done
ok "中継は許可していない相手を拒否する"
denied=$(try "require('http').get('http://egress:3128/denied?since=0',r=>r.pipe(process.stdout))")
grep -qx example.com <<<"$denied" || fail "拒否したhostを返しません: $denied"
ok "拒否したhostを後から読める"
# 一覧のhostは拒否しない（存在しない名前なので、接続に失敗して切れる）
status=$(try "require('http').request({host:'egress',port:3128,method:'CONNECT',path:'listed.invalid:443'}).on('connect',r=>{console.log(r.statusCode);process.exit(0)}).on('error',()=>{console.log('切断');process.exit(0)}).end()")
[ "$status" != 403 ] || fail "egress-allowのhostを拒否します"
ok "egress-allowに書いたhostは拒否しない"
for t in /api/delete /v1/../api/tags; do
  status=$(try "require('http').request({host:'egress',port:11434,path:'$t',method:'DELETE'},r=>{console.log(r.statusCode);process.exit(0)}).end()")
  [ "$status" = 403 ] || fail "中継がOllamaの管理APIを通します: $t $status"
done
ok "Ollamaの管理APIは通さない"

step "backup / restore"
sql "create table e2e(v text); insert into e2e values('before')" >/dev/null
./scripts/backup.sh
cmp -s .env backups/env.latest || fail "env.latestが.envと一致しません"
ok "env.latest が .env と一致"
sql "update e2e set v='after'" >/dev/null
YES=1 ./scripts/restore.sh
[ "$(sql 'select v from e2e')" = before ] || fail "restoreで戻っていません"
ok "restoreで before に戻った"

step "壊れたdumpを拒否"
sql "update e2e set v='current'" >/dev/null
echo broken > backups/corrupt.sql.gz
echo 'create table x(); syntax error;' | gzip > backups/badsql.sql.gz
for f in corrupt badsql; do
  if FILE=backups/$f.sql.gz YES=1 ./scripts/restore.sh; then fail "$f のdumpを受け付けました"; fi
  [ "$(sql 'select v from e2e')" = current ] || fail "$f のrestoreでDBが変わりました"
  ok "$f.sql.gz を拒否し、DBは変わらない"
done
# restoreは失敗したとき、serviceの準備を待たずに終わる
for _ in $(seq 30); do make -s status >/dev/null 2>&1 && break; sleep 2; done
make -s status >/dev/null || fail "restoreの失敗後にserviceが戻っていません"
ok "失敗後もserviceは稼働"

step protect
reject() {
  local why=$1; shift
  if env "$@" YES=1 ./scripts/protect.sh >/dev/null 2>&1; then fail "$why でも保護を設定しました"; fi
  [ ! -e protection.json ] || fail "$why でも保護を書き換えました"
  ok "$why は拒否"
}
reject "CODEOWNERSがない" E2E_CODEOWNERS=
[ "$(sed 's|.*/contents/||' setup.files | tr '\n' ' ')" = ".github/CODEOWNERS .github/workflows/test.yml " ] || fail "CODEOWNERSを追加するPRを作りません"
ok "CODEOWNERSと仮のCIを追加するPRを作り、保護は設定しない"
reject "Appがowner" 'E2E_CODEOWNERS=* @owner @factory[bot]'
reject "ownerのない行がある" $'E2E_CODEOWNERS=* @owner\n/src/'
reject "「*」の行がない" 'E2E_CODEOWNERS=/src/ @owner'
reject "teamがowner" 'E2E_CODEOWNERS=* @org/team'
reject "GitHubがerrorを返す" 'E2E_CODEOWNERS=* @owner' E2E_CODEOWNERS_ERRORS=1
E2E_CODEOWNERS='* @owner  # 人' YES=1 ./scripts/protect.sh
for want in '"contexts": \["test"\]' '"required_approving_review_count": 1' '"require_code_owner_reviews": true' \
  '"require_last_push_approval": true' '"enforce_admins": true'; do
  grep -q "$want" protection.json || fail "保護の設定にありません: $want"
  ok "$(printf %s "$want" | tr -d '\\')"
done

for want in '"include": \["~ALL"\], "exclude": \["refs/heads/ai/\*\*/\*"\]' '"creation" }, { "type": "update" }, { "type": "deletion"'; do
  grep -q "$want" ruleset.json || fail "rulesetにありません: $want"
done
ok "forkは ai/ 以外のbranchを禁止"
E2E_CODEOWNERS='* @owner' YES=1 ./scripts/protect.sh >/dev/null
[ -e ruleset.updated ] || fail "2回目でrulesetが重複します"
ok "再実行はrulesetを更新する"

step credential-helper
(
  export HOME="$work/crhome" TOKEN_DIR="$work/tokens"
  mkdir -p "$HOME" "$TOKEN_DIR"; echo W > "$TOKEN_DIR/write"; echo R > "$TOKEN_DIR/pr"
  git config --global factory.host ghe.example.com; git config --global factory.fork e2e/target-ai
  git config --global credential.https://ghe.example.com.helper "$work/agent/git-credential-factory"
  git config --global credential.https://ghe.example.com.useHttpPath true
  pw() { printf 'protocol=https\nhost=ghe.example.com\npath=%s\n\n' "$1" | GIT_TERMINAL_PROMPT=0 git credential fill 2>/dev/null | sed -n 's/^password=//p'; }
  [ "$(pw e2e/Target-AI.git)" = W ] || fail "forkにpush用のtokenを返しません"
  [ "$(pw e2e/target.git)" = R ] || fail "レビュー向けrepoに読み取り用のtoken以外を返します"
)
ok "forkにはpush用、レビュー向けrepoには読み取り用のtokenを返す"

step open-pr
(
  export HOME="$work/prhome" E2E_PR="$work/pr.args"
  unset GH_HOST; mkdir -p "$HOME"
  git config --global user.name bot; git config --global user.email bot@example.com
  git config --global factory.host ghe.example.com
  git config --global factory.repo e2e/target; git config --global factory.fork e2e/target-ai
  git config --global url."file://$work/fork.git".insteadOf https://ghe.example.com/e2e/target-ai.git
  git init -q --bare fork.git; git init -q prsrc; cd prsrc
  git commit -q --allow-empty -m one
  echo "本文" > ../pr.md
  if ../agent/open-pr E2E-1 "E2E-1: 題名" </dev/null 2>/dev/null; then fail "本文が空でもPRを作ります"; fi
  if ../agent/open-pr E2E-1 ../pr.md </dev/null 2>/dev/null; then fail "タイトルにファイルを受け付けます"; fi
  [ -z "$(git -C ../fork.git for-each-ref)" ] || fail "使い方を間違えたのにpushしています"
  if ../agent/open-pr E2E-1 "E2E-1: 題名" ../none.md 2>/dev/null; then fail "ない本文のファイルを受け付けます"; fi
  if (cd .. && GIT_CEILING_DIRECTORIES=$(dirname "$PWD") agent/open-pr E2E-1 "E2E-1: 題名" pr.md) 2>/dev/null; then fail "repoの外でも続行します"; fi
  echo "本文" | ../agent/open-pr E2E-1 "E2E-1: 題名"
  for want in title="E2E-1: 題名" head=e2e:ai/issue/E2E-1 head_repo=e2e/target-ai base=main body=本文; do
    grep -qxF "$want" "$E2E_PR" || fail "PRの引数にありません: $want"
  done
  git commit -q --allow-empty -m two
  out=$(../agent/open-pr E2E-1 "E2E-1: 題名" ../pr.md)
  [[ "$out" == 更新:* ]] || fail "既存のPRを更新しません"
  [ "$(git rev-parse HEAD)" = "$(git -C ../fork.git rev-parse refs/heads/ai/issue/E2E-1)" ] || fail "forkにpushされていません"
  [ "$(git -C ../fork.git for-each-ref | wc -l)" -eq 1 ] || fail "余分なbranchがあります"
)
ok "本文がない、タイトルがファイルのときはpushせずに止まる"
ok "forkの ai/issue/E2E-1 へpushし、レビュー向けrepoにPRを作る"
ok "2回目はPRを増やさず更新する"

step task
(
  export HOME="$work/prhome" E2E_PR="$work/task.args" E2E_ISSUE="$work/task.issue"
  mkdir -p taskbin task
  cat > taskbin/multica <<'STUB'
#!/bin/sh
case "$1 $2" in
  "repo checkout") git clone -q "$E2E_ORIGIN" target && echo "$PWD/target" ;;
  "issue comment") cat >> "$E2E_ISSUE" ;;
  "issue status") echo "status=$4" >> "$E2E_ISSUE" ;;
esac
STUB
  chmod +x taskbin/multica; cp agent/open-pr agent/task-start agent/task-red agent/task-finish taskbin/
  export PATH="$work/taskbin:$PATH" E2E_ORIGIN="$work/origin.git"
  git init -q --bare -b main origin.git
  git clone -q origin.git seed 2>/dev/null; git -C seed commit -q --allow-empty -m one; git -C seed push -q origin HEAD:main
  cd task
  if task-finish E2E-2 "題名" 2>/dev/null; then fail "task-startなしで続行します"; fi
  task-start E2E-2 >/dev/null
  grep -qx "status=in_progress" "$E2E_ISSUE" || fail "issueを進行中にしていません"
  rm "$E2E_ISSUE"
  if task-finish E2E-2 "題名" 2>/dev/null; then fail "変更がないのにPRを作ります"; fi
  [ ! -e "$E2E_PR" ] && [ ! -e "$E2E_ISSUE" ] || fail "失敗したのにPRかコメントを作っています"
  echo hello > hello.py; mkdir target/.factory; echo 'echo checked; exit 1' > target/.factory/check
  git -C target add .factory; git -C target commit -q -m check
  git -C target update-ref refs/remotes/origin/HEAD HEAD
  for _ in 1 2; do
    out=$(task-finish E2E-2 "題名" 2>&1 || true)
    [[ "$out" == *"testが失敗しました"* ]] && [ ! -e "$E2E_PR" ] || fail "testが失敗しても差し戻しません"
  done
  out=$(task-finish E2E-2 "題名" 2>&1 || true)
  [[ "$out" == *"testが足されていません"* ]] && [ ! -e "$E2E_PR" ] || fail "testがない変更を一度止めていません"
  task-finish E2E-2 "題名" >/dev/null
  [ -f target/hello.py ] || fail "repoの外のファイルを移していません"
  for want in "test: 失敗（終了code 1）" "+hello" checked; do
    grep -qF -- "$want" "$E2E_PR" || fail "PRの本文にありません: $want"
  done
  grep -qx "status=in_review" "$E2E_ISSUE" && grep -qF "作成:" "$E2E_ISSUE" || fail "issueに報告していません"
)
(
  export HOME="$work/prhome" E2E_PR="$work/edit.args" E2E_ISSUE="$work/edit.issue" E2E_ORIGIN="$work/origin.git"
  export PATH="$work/taskbin:$PATH"
  printf 'title' > seed/README.md; git -C seed add README.md; git -C seed commit -q -m readme; git -C seed push -q origin HEAD:main
  mkdir edit; cd edit
  task-start >/dev/null
  echo changed > target/README.md
  out=$(task-finish E2E-3 "題名" 2>&1 || true)
  [[ "$out" == *"もとからある行"* ]] && [ ! -e "$E2E_PR" ] || fail "行が壊れても止まりません"
  git -C target checkout -q "$(git -C target rev-parse origin/main)" -- README.md
  echo added >> target/README.md
  task-finish E2E-3 "題名" >/dev/null || fail "追記でPRを作れません"
  printf 'title\nadded\n' | cmp -s - target/README.md || fail "追記した行が最後の行とつながっています"
  grep -qF "+added" "$E2E_PR" || fail "直したあとPRを作れません"
  # 拒否された接続があれば、PRとissueに追加の頼み方を書く
  mkdir bin; printf '#!/bin/sh\necho registry.invalid\n' > bin/curl; chmod +x bin/curl
  echo more >> target/README.md
  rm "$E2E_PR" "$E2E_ISSUE"  # 代用のghは、このファイルがあるとPRがあると見なす。本文は新しいPRにだけ入る
  PATH="$PWD/bin:$PATH" task-finish E2E-3 "題名" >/dev/null || fail "拒否した接続があるとPRを作れません"
  for f in "$E2E_PR" "$E2E_ISSUE"; do
    grep -qF "タイトル: registry.invalid への接続を許可する" "$f" || fail "接続の追加の頼み方がありません: $f"
  done
)
(
  export HOME="$work/prhome" E2E_PR="$work/tdd.args" E2E_ISSUE="$work/tdd.issue" E2E_ORIGIN="$work/origin.git"
  export PATH="$work/taskbin:$PATH"
  mkdir seed/.factory; echo 'bash test.sh' > seed/.factory/check
  printf '#a\n#b\necho 1\n' > seed/app.sh; printf '#x\n#y\ntrue\n' > seed/test.sh
  git -C seed add -A; git -C seed commit -q -m app; git -C seed push -q origin HEAD:main
  mkdir tdd; cd tdd
  task-start >/dev/null
  if task-red >/dev/null 2>&1; then fail "testがないのに失敗の確認が通ります"; fi
  printf '#x\n#y\n[ "$(bash app.sh)" = 2 ]\n' > target/test.sh
  printf '#a\n#b\necho 2\n' > target/app.sh
  out=$(task-red 2>&1 || true)
  [[ "$out" == *"先にcodeが変わっています"* ]] || fail "codeを先に変えても止まりません"
  git -C target checkout -q HEAD -- app.sh
  printf '#x\n#y\ntrue # still\n' > target/test.sh
  out=$(task-red 2>&1 || true)
  [[ "$out" == *"成功してしまいました"* ]] || fail "失敗しないtestを受け付けます"
  printf '#x\n#y\n[ "$(bash app.sh)" = 2 ]\n' > target/test.sh
  task-red >/dev/null || fail "失敗するtestを受け付けません"
  printf '#a\n#b\necho 2\n' > target/app.sh
  out=$(task-finish E2E-4 "題名" 2>&1 || true)
  [[ "$out" == *"testの行が消える"* ]] || fail "testの行が消えても止まりません"
  task-finish E2E-4 "題名" >/dev/null || fail "TDDの手順でPRを作れません"
  grep -qF "直す前のコードに今回のtestを当てた結果" "$E2E_PR" && grep -qF "確認してください" "$E2E_PR" || fail "直す前の失敗か警告が本文にありません"
  # task-redを使わず、testだけを足した場合と、repoの中でtask-startした場合
  cd "$work"; mkdir auto; cd auto
  export E2E_PR="$work/auto.args"
  task-start >/dev/null; (cd target && task-start >/dev/null)
  printf '#x\n#y\ntrue\n# more\n' > target/test.sh
  out=$(task-finish E2E-5 "題名" 2>&1 || true)
  [[ "$out" == *"直す前のコードでも成功します"* ]] && [ ! -e "$E2E_PR" ] || fail "testだけの変更で止まりません"
  printf '#x\n#y\ntrue\n[ "$(bash app.sh)" = 2 ]\n' > target/test.sh
  printf '#a\n#b\necho 2\n' > target/app.sh
  task-finish E2E-5 "題名" >/dev/null || fail "task-redなしでPRを作れません"
  grep -qF "直す前のコードに今回のtestを当てた結果" "$E2E_PR" || fail "直す前の失敗が本文にありません"
  if grep -qF ".task-" "$E2E_PR"; then fail "内部のfileがPRに混ざります"; fi
)
ok "足したtestを直す前のコードでも実行し、testを弱める変更は一度止めて本文に残す"
ok "元の行が変わるときは一度止まって差分と直し方を出す"
ok "task-startとtask-finishで、差分とtestの結果を載せたPRを作り、issueに報告する"
ok "task-startなし、変更なしでは何も作らない"

step issue
printf '# 題名 "$(id)"\n\n## 目的\n本文\n' > draft.md
printf '# 題名\n' > nobody.md
printf '本文だけ\n' > notitle.md
printf '# 題名\n\n見える\033[8m隠れる\n' > escape.md
for f in nobody notitle escape; do
  if FILE=$f.md YES=1 ./scripts/issue.sh >/dev/null 2>&1; then fail "$f の下書きを受け付けました"; fi
  ok "$f.md は拒否"
done
if echo n | make -s issue FILE=draft.md >/dev/null 2>&1; then fail "断ってもissueを作りました"; fi
if dc exec -T agent test -e /home/agent/issue; then fail "確認の前にissueを作りました"; fi
ok "yと答えるまで作らない"
out=$(echo y | make -s issue FILE=draft.md)
[[ "$out" == *"作成: E2E-7"* ]] || fail "issueを作れません"
dc exec -T agent cat /home/agent/issue | cmp - <(sed '1s/^# //' draft.md) || fail "タイトルか本文が下書きと違います"
ok "タイトルと本文がそのまま届く"

step "停止の検知"
dc stop agent >/dev/null 2>&1
if make -s status >/dev/null 2>&1; then fail "agentが止まってもstatusが成功します"; fi
ok "agent停止で status が失敗する"

echo
echo "e2e: OK"
