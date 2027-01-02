# software-factory

常時稼働のMac上で、issueをagentに渡してPRまで作らせる環境です。
serverは[Multica](https://github.com/multica-ai/multica)、agentはCodex CLI。どちらもcontainerで動きます。

**作業を頼むだけの人は[頼み方](docs/usage.md)を読んでください。** 以下は環境を用意する人向けです。

## 動かす

`~/software-factory`に置く前提です（cronの例がこの場所を使います）。

```bash
make start     # ツールの導入、VM・server起動、agent imageのbuild
make login     # tokenとGitHub Appの鍵を登録し、Developer agentを作る
make protect   # 人の承認とCI通過をmergeの条件にする
```

`make protect`には、人間レビュー向けrepoのdefault branchの`.github/CODEOWNERS`が必要です。ない場合は、`make protect`が追加するPRを作れるので、mergeしてからもう一度実行します（CIもなければ、仮のCIを一緒に足します）。private repoでbranch protectionを使うには、GitHubの有料プランが必要です。

```
* @<人のGitHub user名> @<もう一人>
```

承認できるのはここに書いた人だけになります。agentのPRの作者は`<App名>[bot]`なので、ownerが承認できます。自分のPRは自分で承認できないので、**ownerが1人だと、その人が作ったPRはmergeできません。**

`make start`は何度実行しても構いません。Macの再起動後もこれだけで全体が戻ります。
他のコマンドは`make`で一覧できます。

### 用意するもの

- Apple siliconのMac、macOS 26以降、Homebrew
- GitHub App（下の「GitHub Appを作る」）
- Multicaの機械アカウントにするメールアドレス（自分とは別のもの）
- 壊れてもよい試験用repoと、そのAI操作向けfork（CIでテストが走るもの）

### Rancher Desktopを使う場合

`make start`の前に次を済ませます。Colimaは導入も起動もしません。

- container engineを`dockerd (moby)`にして起動する
- VMのメモリは4GBを目安にする（小さなrepoなら2GBでも動いた。buildやtestが重いrepoは増やす）。多くするとMacで動かすmodelのメモリが足りなくなる。Kubernetesは使わないのでオフにする
- `make protect`を使うなら`brew install gh`

### GitHubのrepoと権限

社内のGitHub Enterprise Serverを前提にします（3.17〜3.19のAPI仕様で確認）。agentはAI操作向けforkにpushし、人間レビュー向けrepoへPRを出します。

agentはGitHub Appとして操作します。**GitHub App**は、人のアカウントとは別のtool用の身分です。**秘密鍵**は、Appのtokenを何度でも作れるファイルです。秘密鍵は`token` containerだけが持ち、agentには1時間で切れるtokenだけを渡します（30分ごとに作り直します）。

| repo | `.env` | agentが受け取るtokenの権限 |
|---|---|---|
| 人間レビュー向け | `REPO` | Contentsは**読み取りだけ**、Pull requestsは読み書き |
| AI操作向けfork | `FORK_REPO` | 上に加えて、push用のtoken（Contentsの読み書き） |

2つのrepoは、同じownerに置きます。`make protect`は`REPO`にbranch protectionを、`FORK_REPO`に「`ai/`で始まるbranch以外は変更禁止（adminを除く）」のrulesetを設定します。**forkで他のbranchを使っている人は、pushできなくなります。**

| branch | 使う人 |
|---|---|
| `ai/issue/<ID>` | Multicaのagent。1 issue、1 branch、1 PR |
| `ai/<user名>/<topic>` | [個人のNoodle](docs/noodle.md) |

- 必須にするCIが、forkからのPRで動くことを確かめる。動かないとmergeできない。`pull_request_target`は、agentのcodeをsecretが見える状態で動かしうるので使わない
- 社内CAの証明書が要る場合は、`agent/ca/`に`.crt`を置いてcommitする
- forkを分けない場合は、`FORK_REPO`に`REPO`と同じ値を入れる。agentはそのrepoに書けるので、`make protect`が必須

### GitHub Appを作る

Macの端末で`make login`すると、ダイアログが順に出て、必要なページを開きます。下は、SSHで行う場合や、手で作る場合の手順です。

1. Settings → Developer settings → GitHub Apps → **New GitHub App**（organizationのrepoなら、organizationのSettingsから）
2. 名前とHomepage URLを入れ、**Webhook**の「Active」を外す
3. Repository permissionsで、**Contents**と**Pull requests**を「Read and write」にする。ほかは付けない
4. 「Only on this account」で作り、表示された**App ID**を控える
5. **Generate a private key**で、秘密鍵（`.pem`）をdownloadする
6. **Install App**で、「Only select repositories」を選び、`REPO`と`FORK_REPO`だけに入れる

### make loginで聞かれるもの

| 聞かれるもの | 作る場所 | 権限 |
|---|---|---|
| Multicaのtoken | 機械アカウントでログイン → Settings → Developer access → API tokens | role `member` |
| OpenAI API key | OpenAIのdashboard | 利用上限を設定しておく |
| GitHub AppのApp ID | Appの設定画面 | 上の「GitHub Appを作る」 |
| 秘密鍵（`.pem`）のpath | 同上 | Macのkeychainに保存します。保存後、ファイルは削除して構いません |

Multicaのtokenの有効期限は既定で90日です。切れるとagentが止まるので、期限前に作り直して`make login`します。

秘密鍵はkeychainから読み、`make start`と`make login`のときに`token` containerへ渡します。container内（DockerのVM）には、containerを消すまで残ります。SSHで入ったMacでkeychainを読めない場合は、`security unlock-keychain`を実行してください。

ChatGPT契約で使う場合は`CODEX_AUTH=device make login`。期限切れのときも`make login`をやり直します。

### 画面で行う設定（ownerの権限が必要）

MulticaのSettings → Codeで**人間レビュー向けrepo**のURLを登録し、Agent Git identityを`Runtime host Git identity`にします（日本語の画面では「ランタイムホストの Git ID を使用」）。既定は`multica[bot]`なので、必ず変えます。

次に、Settings → ワークフローとステータスで、バックログの「自動開始」をオフにします。v0.19で新しく作ったworkspaceはオンになっていて、担当を付けたバックログのissueがすぐに始まります。

![バックログの「自動開始」](docs/images/setting-backlog.png)

### MacのOllamaを使う（OpenAIの料金をかけない）

agentのLLMを、同じMacで動かすOllama（0.13.3以降）に変えます。**Macの構成だけです。** k8sは対応していません。

1. Ollamaを起動しておきます。contextは`make start`がmodelに設定するので、Ollama側の設定は要りません（16GBのMacでは32768で動かしています）
2. `ollama pull <model>`で、tool呼び出しに対応したmodelを取得します
3. `OLLAMA_MODEL=<model> make start`を実行します。値は`.env`に残ります。`make start`は、context（`OLLAMA_CONTEXT`、省略時32768）とtemperature（`OLLAMA_TEMPERATURE`、省略時0.3）を設定した`sf-<model>`を作って使い、Developerに渡すMulticaの指示を最小限にします。初めての場合は続けて`make login`します（OpenAIのkeyは聞かれません）

- containerからは`host.docker.internal:11434`で接続します。届かない場合にOllamaを`0.0.0.0`で待ち受けさせると、同じnetworkの人が認証なしで使えるので、firewallで絞ってください
- agentはOllamaの管理APIにも届くので、modelの削除などができます
- cloudのmodelは、コードが外部に送られるので指定できません
- OpenAIに戻すには、`.env`の`OLLAMA_MODEL`の行を消し、`docker compose -p software-factory exec agent rm /home/agent/.codex/config.toml`を実行して、`make login`します

### 同じWi-Fiのスマートフォンから見る

`.env`に次を足して、`make start`します。`192.168.0.12`はMacのIPに置き換えます（`ipconfig getifaddr en0`）。

```
WEB_BIND=0.0.0.0
FRONTEND_ORIGIN=http://192.168.0.12:3000
CORS_ALLOWED_ORIGINS=http://localhost:3000,http://192.168.0.12:3000
ALLOW_SIGNUP=false
```

- 通信は暗号化されません。信頼できるnetworkでだけ使います
- `ALLOW_SIGNUP=false`は、初回の登録が終わってから足します
- やめるときは、この4行を消して`make start`します

### Macを常時稼働にする

```bash
sudo pmset -a sleep 0 disksleep 0 autorestart 1
```

システム設定 → 共有で「リモートログイン」をオンにします。FileVaultは有効のまま、再起動後はSSHでunlockしてから`make start`を実行します。

## 調整する

| 変えたいもの | 場所 |
|---|---|
| agentへの指示 | `agents/*.md`を編集して`make start`（画面で変えた指示は上書きされる） |
| 計画・レビュー担当を足す | `agents/optional/`から`agents/`へ移して`make start`。工程はSettings → Workflowsで作る |
| 言語runtimeやtest用ツール | `agent/Dockerfile`を編集して`make start` |
| 並列数・agentのメモリ | `.env`に`AGENT_CONCURRENCY`（既定1）、`AGENT_MEMORY`（既定5g）を足して`make start` |
| VMの大きさ | `.env`に`COLIMA_CPU`（4）、`COLIMA_MEMORY`（8）、`COLIMA_DISK`（100）を足して`colima stop`、`make start` |
| MulticaとCodexのversion | `versions.env`（MulticaはCompose定義のhashも更新） |

## 守りの範囲

- agentは非rootのcontainerで動き、backendとだけ通信できます。DBには届かず、Dockerのsocketも渡しません。
- agentはMulticaとOpenAIのtokenを読めます。GitHubは、1時間で切れるtokenだけを読めます。秘密鍵は読めません。
- agentが接続できるのは、GitHubと、使うLLM（OpenAIかOllama）だけです（Macの構成）。packageの取得などで足すときは、対象のrepoに`.factory/egress-allow`（1行に1host、443番だけ）を置きます。`main`にmergeされた内容だけが効き、`make start`か30分以内に反映されます。k8sはNetworkPolicyだけで、接続先のhostは絞っていません。
- 接続先を足すとき: 拒否があると、PRの本文とissueのcommentに、そのまま使える依頼文が出ます。それでissueを作り、できたPRをmergeします。PRがないまま終わった場合は、`docker compose -p software-factory logs egress`の「拒否」の行で確認します。
- mergeの関門はGitHubのbranch protectionで強制します。計画の承認などMultica上の工程は、強制ではありません。

## バックアップと監視

```cron
15 3 * * * cd $HOME/software-factory && ./scripts/backup.sh >> backups/backup.log 2>&1
*/5 * * * * cd $HOME/software-factory && PATH=/opt/homebrew/bin:$PATH make -s status >/dev/null && curl -fsS https://monitor.example.com/ping/ID
```

`backups/`にはsecretも入るので、複製先に注意してください。添付ファイルのvolumeは対象外です。

### 復元

```bash
make restore                                  # 最新のbackupに戻す
make restore FILE=backups/20261229-031500.sql.gz
```

直前のDBは`backups/pre-restore-*.sql.gz`に残ります。読み込みに失敗した場合、DBは変わりません。

別のMacへ移すときは、`backups/env.latest`を`.env`に置いてから`make start`、`make restore`の順に実行します。agentの認証は移らないので`make login`をやり直します。

## 詳しい説明

- [構成と処理の流れ](docs/architecture.md)
- [k8sで動かす](docs/k8s.md)
- [個人の試行錯誤にNoodleを使う](docs/noodle.md)
- [検証状況と未決事項](docs/status.md)
