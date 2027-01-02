# software-factory

issueをagentに渡してPRまで作らせる環境。使い方は`README.md`（k8sは`docs/k8s.md`）、構成図は`docs/architecture.md`、検証状況と未決事項は`docs/status.md`。

## 構成

| 対象 | 動く場所 | 定義 |
|---|---|---|
| server（Multica） | Mac: Compose、k8s: 公式Helm chart（このrepoの外で導入） | `compose.yml`は公式定義への差分 |
| agent（Multica daemon + Codex CLI） | Mac: Compose、k8s: StatefulSet | `agent/Dockerfile`、`k8s/` |
| Noodleの画面とskill | 各自の環境 | `noodle/light-ui.patch`（Noodleのsourceに当てる）、`noodle/skills/` |
| agentへの指示 | `make start`と`make k8s-deploy`で反映 | `agents/*.md`（ファイル名がagent名） |

- 操作の入口は`Makefile`、処理は`scripts/`、共通関数は`scripts/lib.sh`
- `TARGET=k8s`を付けると`backup`、`restore`、`issue`がcluster側を操作する
- versionは`versions.env`だけで管理する。Multicaを上げるときはCompose定義のhashも更新する

## 変更したら確認する

```bash
shellcheck -S warning scripts/*.sh
kubectl kustomize k8s
bash .agents/skills/e2e/run.sh   # 範囲は .agents/skills/e2e/SKILL.md
bash .agents/skills/e2e/ui.sh    # Multicaのversionや画面操作に触れたとき
bash .agents/skills/e2e/noodle.sh # docs/noodle.mdかnoodle/に触れたとき
```

- 利用者向けの手順が変わるときは`README.md`か`docs/k8s.md`も直す
- 構成や処理の流れが変わるときは`docs/architecture.md`も直す
- 確認できた範囲と、代用品で確認した範囲を分けて`docs/status.md`に書く

## 守ること

- `/var/run/docker.sock`をagentに渡さない。VMのrootを渡すのと同じになる
- agentを`default` networkに入れない。DBに届くようになる
- secretをimage、引数、logに出さない。tokenは標準入力で渡す
- `docker compose down -v`、`colima delete`を実行しない。DBとagentの認証が消える（e2eの`sf-e2e` projectは例外）
- `software-factory`自体をagentの対象repoにしない。agentが自分の権限を書き換えるPRを出せる
- macOS標準のbash 3.2とGNU Make 3.81で動く書き方にする

## 決めたことと理由

- Multica: チームへ広げるときに、役割とagentごとの実行権限がある。Symphonyは評価用prototype、Fabroは権限の区別がない
- GitHubはGitHub Appで認証: PRの作者がbotになり、人が承認できる。秘密鍵は`token` container（k8sはsidecar）だけに渡し、agentには1時間で切れるtokenを渡す
- Multicaは機械アカウントで認証: agentは自分のtokenを読める
- mergeの関門はGitHubのbranch protection: Multicaの工程はagentの判断で進められ、強制にならない
- agentはAI操作向けforkにだけ書ける: 人間レビュー向けrepoはReadなので、PRを通さない経路がない。branchは`ai/issue/<ID>`、pushとPRは`agent/open-pr`に任せる
- 個人の試行錯誤はNoodle、チームの仕事はMultica: つなぐのはPRと、人が確認して作るissue（`make issue`）。Noodleには渡し先のtokenを置かない。Noodleには複数人の権限とcontainerの隔離がない
- 承認する人には、差分より先に証拠を見せる: agentの要約ではなく、実行したcommandと出力の記録を出す。差分も残す（testを弱めた変更は、実行結果では分からない）
- 承認はCODEOWNERSの人に限る: 承認数だけでは、botが人のPRを承認できる
- agentはDeveloperの1つから: 計画とレビューは`agents/optional/`に分けてある
- 隔離の境界はcontainer: Multica daemonはLinuxのCodexをsandboxなし（`danger-full-access`）で動かす
- k8sは社内オンプレ。CIとGitOpsは使わず、`make k8s-deploy`で手元から反映する
- k8sのログインは招待制のメール確認コード。Multicaに汎用OIDCがなく、会社のmailboxがOktaで守られているため、Googleログインやproxyは足さない
- k8sのDBはHelm chart内蔵のPostgres。backupは手元のMacにも置く
