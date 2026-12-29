# software-factory

常時稼働のMac上で、issueをagentに渡してPRまで作らせる環境。使い方はREADME.mdを参照。

## 構成

- server: Multica。公式Compose定義を`versions.env`のversionとhashで固定し、`.cache/`へ取得する。`compose.yml`はその差分
- agent: `agent/Dockerfile`のcontainerで、Multica daemonがCodex CLIを起動する
- `scripts/lib.sh`: 共通関数。`dc`がcompose、`want`が環境変数→.env→入力の順に値を決める
- `agents/*.md`: agentへの指示。ファイル名がagent名になり、`make agents`で反映する

## 決めたことと理由

- Multicaを選んだ: チームへ広げるときに、役割とagentごとの実行権限があるため。Symphonyは評価用prototype、Fabroは権限の区別がない
- 認証は機械アカウントで行う: agentは自分のtokenを読める。また、PRの作成者は自分のPRを承認できない
- mergeの関門はGitHubのbranch protectionに置く: Multicaの工程はagentの判断で進められ、強制にならない
- 最初はDeveloperの1 agentだけにする: 計画承認とレビューは`agents/optional/`に分けてある

## 守ること

- `/var/run/docker.sock`をagentに渡さない。VMのrootを渡すのと同じになる
- agentを`default` networkに入れない。DBに届くようになる
- secretをimage、引数、logに出さない。tokenは標準入力で渡す
- `docker compose down -v`を実行しない。DBとagentの認証が消える
- macOS標準のbash 3.2とGNU Make 3.81で動く書き方にする

## 検証状況（2026-12-28）

Linux上で、代用imageと偽のMultica serverを使って確認済み:
start、login、agents、check、backup（保存処理のみ）、再起動後の復帰、agentからDBへ届かないこと。protectは偽の`gh`で確認。
`k8s/agent.yaml`はschema検査のみ。

追加で確認済み（multica 0.18.0とcodex-cli 0.180.0の実物、Linux container）:
Compose定義のhash一致、scriptsが使うCLI引数の存在、`multica login --token`への標準入力渡し（偽server）、shellcheck（infoのみ）。
`compose.yml`の制限下では`codex sandbox`（bwrap）が起動しないが、Multica daemonはLinuxで`danger-full-access`を書くので使われない（`codex_sandbox.go`で確認）。隔離の境界はcontainerだけ。

restoreは実物のPostgresと代用のservice containerで往復を確認済み。実物のMultica serverでは未確認。

`make k8s-deploy`は偽の`docker`、`kubectl`と実物の`kubectl kustomize`で確認。社内オンプレのcluster、CIとGitOpsはなし、scriptで運用する。
k8sのDBはHelm chart内蔵のPostgresを使い、`TARGET=k8s`のbackup／restoreで手元のMacに保存する（偽の`kubectl`と実物のPostgresで確認）。

未確認:
1. Mac実機での`make start`（Homebrewの導入、Colimaの起動、`--mount`の指定）
2. `agent/Dockerfile`の実際のbuild
3. 本物のMulticaとGitHubでの、issueからPRまでの通し
4. 実クラスタでの`k8s/`

## 次にやること

1. Mac実機で`make start`を通し、出た問題を直す
2. `make login`、`make protect`のあと、READMEの順で小さなissueを1つPRまで通す
3. 業務repoをつなぐ前に、agentの外向き通信の扱いを決める

## 確認が必要な前提

GitHubは`github.com`、agentはCodex、VMはColimaを仮に置いている（Rancher Desktopも可。実機未確認）。
GitHub Enterprise Serverを使う場合は、`scripts/login.sh`、`scripts/protect.sh`、`k8s/agent.yaml`のNetworkPolicyが変わる。
agentのテストにDockerが要る場合の構成（DinD）は未実装。
