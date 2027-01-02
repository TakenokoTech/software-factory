---
name: e2e
description: software-factoryの動作をend-to-endで確認する。scripts/、compose.yml、agent/、Makefileを変えたあと、完了を報告する前に使う。docs/noodle.mdを変えたとき、Noodleを上げるときにも使う。
---

# e2e

```bash
bash .agents/skills/e2e/run.sh
```

Dockerが動いている環境で実行する。最後に`e2e: OK`と出れば成功。失敗したら、失敗した行とlogを報告する。

実行のたびに`.cache/e2e/report.html`ができる（失敗時も）。stepごとの結果と、出力を画像にしたscreenshotが入る。結果を報告するときは、このfileを利用者に渡す。screenshotには`node`とPlaywrightが必要で、ない場合は文字だけになる。

## 確認する範囲

| 実物 | 代用品（`fake/`） |
|---|---|
| `scripts/`、`compose.yml`、公式Compose定義、network分離、Postgres | Multicaのserverとcli、Codex、`gh`、`git`、GitHubのtoken発行 |

順に、start（secretの生成） → login → 再start → status → agentがtokenを読めて、秘密鍵は持たないこと → `github-token`が要求する権限（代用のGitHub API） → agentからDBへ届かないこと → backup（`env.latest`） → restore → 壊れたdumpの拒否 → protect（不正なCODEOWNERSの拒否、forkのruleset、必須CI、承認の条件、`enforce_admins`） → credential helper（repoごとのtokenの使い分け） → `open-pr`（forkへのpushとPR作成） → `make issue`（不正な下書きの拒否、確認、内容の一致） → 停止の検知。

実環境を壊さないように、repoを`.cache/e2e/`へ写し、project名`sf-e2e`と別のportで動かす。

## UIの確認

```bash
bash .agents/skills/e2e/ui.sh
```

Multicaを上げたとき、`scripts/login.sh`、`scripts/agents.sh`、`scripts/issue.sh`、`README.md`の画面操作を変えたときに使う。数分かかる。Docker、Go、Node、pnpm、Playwrightが必要。

`versions.env`のversionのMulticaをsourceからbuildして起動し、ログイン → botの招待と参加 → API token → `login.sh`で`Developer`を作成 → `make issue`のissueが始まらないこと → issueの割り当て → agentがtaskを開始、をbrowserで確認する。screenshot付きの`.cache/e2e/ui-report.html`ができる。

serverは公式imageではなくsourceのbuild。agentの`gh`と`git`は代用品で、issueからPRまでは確認しない。画面の文言で操作するので、Multicaを上げると`ui.js`の修正が要ることがある。

## Noodleの確認

```bash
bash .agents/skills/e2e/noodle.sh
```

`docs/noodle.md`か`noodle/`を変えたとき、Noodleを上げるときに使う。約40秒、初回はbuildで1分ほど増える。Go、Node、pnpm、Playwrightが必要で、Dockerは要らない。

`docs/noodle.md`のbuildとbranchの手順をそのまま抜き出して実行するので、手順が壊れると失敗する。本物のNoodleの画面で、承認前にmergeされない → 承認 → 停止と再開 → 2件目の承認 → 却下 → push、と、承認画面に証拠（条件、command、出力）が出ること、証拠がなければ警告が出ること、承認を連打しても次の作業がmergeされないこと、handoffの下書きが残ることを確認し、screenshot付きの`.cache/e2e/noodle-report.html`を作る。別の版は`NOODLE_BIN=<path>`で試せる（v0.1.5のrelease版は、承認なしでmergeするので失敗する。patchを当てない標準の画面は、証拠の確認で失敗する）。

### ボタンごとのシナリオ

```bash
bash .agents/skills/e2e/noodle.sh scenarios
SCENARIO=停止 bash .agents/skills/e2e/noodle.sh scenarios   # 名前に「停止」を含むものだけ
```

`noodle/light-ui.patch`の画面を変えたときに使う。[noodle-buttons.feature](noodle-buttons.feature)（日本語のGherkin）を、`scenarios.js`がPlaywrightで実行する（2件ずつ同時）。多く同時に起動すると、起動直後のprocessが打ち切られて失敗することがあった。cucumberは使わないので、`背景`、`シナリオアウトライン`、表、tagは書けない。約40秒。結果は`.cache/e2e/noodle-scenarios.txt`。

ボタンを足したり動きを変えたりしたら、シナリオも直す。書ける文は`scenarios.js`の`STEPS`にあるものだけで、足りなければ`STEPS`に足す。押した結果は、画面の表示だけでなく、git、worktree、agentの記録などの実物で確かめる文を書く。失敗したら、表示されたdirectoryの`failed.png`と`noodle.log`を見る。最後の「押していないボタン」は漏れを探す手がかりで、合否には使わない。

Codexは代用品で、GitHubは手元のbare repo。LLMによる計画と実装、PRの作成、`INSTALL.md`に沿ったskillの作成は確認しない。

## これで確認できないこと

`agent/Dockerfile`のbuild、本物のMulticaとCodexの挙動、issueからPRまで、`TARGET=k8s`、Mac固有の処理。
変更がここに触れる場合は、`docs/status.md`に未確認と書き、OKを根拠に確認済みにしない。

本物を使う確認は、tokenと利用料が必要で、対象repoにPRができる。利用者の承認を得てから、`README.md`の手順で試験用repoに対して行う。

## scriptsを変えたとき

`multica`、`codex`、`gh`の呼び方を増やしたら、`fake/`にも足す。代用品は知らない引数で失敗するようにしてある。
