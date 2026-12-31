#!/bin/bash
# docs/noodle.mdの手順を抜き出して実行し、本物のNoodleの画面で承認と却下をする
# 引数にscenariosを付けると、noodle-buttons.featureのボタンごとのシナリオを実行する
# 別の版を試すとき: NOODLE_BIN=<noodleのpath> bash noodle.sh
set -euo pipefail
skill=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$skill/../../.." && pwd)
doc="$repo/docs/noodle.md"
cache="$repo/.cache/e2e"
port=13747
script=noodle
report="$cache/noodle-report.html"
if [ "${1:-}" = scenarios ]; then
  script=scenarios
  port=13800
  report="$cache/noodle-scenarios.txt"
fi

for c in git go node pnpm curl; do
  command -v "$c" >/dev/null || { echo "$c が必要です" >&2; exit 1; }
done
if curl -s --noproxy '*' -o /dev/null "http://localhost:$port"; then echo "port $port が使用中です" >&2; exit 1; fi

# 見出しの下にある最初のbash blockを取り出す
block() {
  awk -v h="## $1" '$0 == h {s=1; next} s && /^## / {exit} s && /^```bash$/ {b=1; next} b && /^```$/ {exit} b' "$doc"
}

mkdir -p "$cache"
commit=$(block 入れる | awk '$1 == "git" && $2 == "checkout" {print $3}')
[ -n "$commit" ] || { echo "docs/noodle.md からNoodleのcommitを読めません" >&2; exit 1; }
block 入れる | sed "s#<software-factory>#$repo#" >"$cache/noodle-build.sh"
# 手順かpatchが変わったらbuildし直す
src="$cache/noodle-src-$(cat "$cache/noodle-build.sh" "$repo/noodle/light-ui.patch" | git hash-object --stdin)"
if [ ! -x "$src/noodle/bin/noodle" ]; then
  echo "== build（log: $src/build.log）"
  # 途中で失敗したcloneを残さない
  rm -rf "$src"
  mkdir -p "$src"
  (cd "$src" && bash -euo pipefail "$cache/noodle-build.sh") >"$src/build.log" 2>&1 || { tail -20 "$src/build.log" >&2; exit 1; }
fi
bin="${NOODLE_BIN:-$src/noodle/bin/noodle}"

echo "== 準備（docs/noodle.mdのbranchの手順）"
work=$(mktemp -d "$cache/noodle.XXXXXX")
export GIT_CONFIG_GLOBAL="$work/gitconfig"
git config --global user.name e2e
git config --global user.email e2e@example.com
git config --global advice.detachedHead false
git init -q --bare "$work/review.git"
git init -q --bare "$work/fork.git"
git -C "$work/review.git" symbolic-ref HEAD refs/heads/main
git -C "$work/fork.git" symbolic-ref HEAD refs/heads/main
git init -q "$work/seed"
cd "$work/seed"
git symbolic-ref HEAD refs/heads/main
mkdir -p .agents
cp -R "$src/noodle/examples/minimal/.agents/skills" .agents/skills
git add -A
git commit -qm base
git push -q "$work/fork.git" main
# forkのmainが古い状態から始める
git commit -q --allow-empty -m "newer main"
git push -q "$work/review.git" main

cd "$work"
block branchを用意する | sed -e "s#https://<host>/<AI操作向けfork>.git#file://$work/fork.git work#" \
  -e "s#https://<host>/<人間レビュー向けrepo>.git#file://$work/review.git#" \
  -e 's#<repo>#work#' -e 's#<user名>/<topic>#me/topic#' >setup.sh
if grep '<' setup.sh; then echo "docs/noodle.md に置き換えられない箇所があります" >&2; exit 1; fi
bash -euo pipefail setup.sh >setup.log 2>&1 || { cat setup.log >&2; exit 1; }

cd work
block 証拠を見て承認する | sed "s#<software-factory>#$repo#" | bash -euo pipefail >/dev/null
block チームの仕事にする | sed "s#<software-factory>#$repo#" | bash -euo pipefail >/dev/null
printf '# Todos\n\n1. [ ] add\n2. [ ] sub\n3. [ ] mul\n4. [ ] handoff: mul\n' >todos.md
mkdir -p .noodle/adapters
cp "$src/noodle"/defaults/adapters/backlog-* .noodle/adapters/
chmod +x .noodle/adapters/*
cat >.noodle.toml <<TOML
mode = "supervised"

[routing.defaults]
provider = "codex"
model = "fake-model"

[adapters.backlog.scripts]
sync = ".noodle/adapters/backlog-sync"
add = ".noodle/adapters/backlog-add"
done = ".noodle/adapters/backlog-done"
edit = ".noodle/adapters/backlog-edit"

[server]
port = $port
TOML
mkdir "$work/bin"
cp "$skill/fake/noodle-codex" "$work/bin/codex"

echo "== noodle start"
# playwrightがglobalにある環境でも読めるようにする
NODE_PATH="${NODE_PATH:-$(npm root -g)}" PATH="$work/bin:$PATH" NOODLE_NO_BROWSER=1 \
  env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy \
  node "$skill/${script}.js" "$work" "$bin" "$port" "$report" "$commit"
