# software-factory

常時稼働のMac上で、issueをagentに渡してPRまで作らせる環境です。
serverは[Multica](https://github.com/multica-ai/multica)、agentはCodex CLI。どちらもcontainerで動きます。

## 動かす

`~/software-factory`に置く前提です（cronの例がこの場所を使います）。

```bash
make start     # ツールの導入、VM・server起動、agent imageのbuild
make login     # 機械アカウントのtokenを登録し、Developer agentを作る
make protect   # 人の承認とCI通過をmergeの条件にする
```

`make start`は何度実行しても構いません。Macの再起動後もこれだけで全体が戻ります。
他のコマンドは`make`で一覧できます。

### 用意するもの

- Apple siliconのMac、macOS 26以降、Homebrew
- 自分とは別のGitHub機械アカウント（自分のtokenでPRを作ると、自分では承認できません）
- 壊れてもよい試験用repo（CIでテストが走るもの）

### Rancher Desktopを使う場合

`make start`の前に次を済ませます。Colimaは導入も起動もしません。

- container engineを`dockerd (moby)`にして起動する
- VMのメモリを8GB以上にする（agentの上限だけで5GB）。Kubernetesは使わないのでオフにする
- `make protect`を使うなら`brew install gh`

### make loginで聞かれるもの

| token | 作る場所 | 権限 |
|---|---|---|
| Multica | 機械アカウントでログイン → Settings → Developer access → API tokens | role `member` |
| OpenAI API key | OpenAIのdashboard | 利用上限を設定しておく |
| GitHub | 機械アカウントのfine-grained token | 対象repoのみ。Contents・Pull requestsのRead and write |

Multicaのtokenの有効期限は既定で90日です。切れるとagentが止まるので、期限前に作り直して`make login`します。

ChatGPT契約で使う場合は`CODEX_AUTH=device make login`。期限切れのときも`make login`をやり直します。

### 画面で行う設定（ownerの権限が必要）

MulticaのSettings → Codeで対象repoのURLを登録し、Agent Git identityを`Runtime host Git identity`にします（日本語の画面では「ランタイムホストの Git ID を使用」）。既定は`multica[bot]`なので、必ず変えます。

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
- agentは登録したtokenを読めます。tokenの権限が、そのままagentの権限です。
- **外部への通信は制限していません。** 業務repoをつなぐ前に扱いを決めてください。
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

## k8sへ移す

初回だけ行う準備:

1. serverを公式Helm chartで入れる（[手順](https://github.com/multica-ai/multica/blob/main/SELF_HOSTING.md#kubernetes-deployment-alternative)）。release名とnamespaceは`multica`にする
2. `docker login`でregistryにログインする
3. namespaceとsecretを作る。tokenのファイルは末尾に改行を入れない

```bash
kubectl create namespace multica-agents
kubectl -n multica-agents create secret generic agent-dev \
  --from-file=multica=k8s/multica.token --from-file=openai=k8s/openai.token --from-file=github=k8s/github.token
```

deploy:

```bash
make k8s-deploy
```

差分を表示して確認したあと、imageをbuildしてpushし（tagはcommit ID）、適用して`agents/*.md`を反映します。戻すときは、前のcommitをcheckoutして同じcommandを実行します。nodeがarm64なら`PLATFORM=linux/arm64`を付けます。

tokenを更新するときは、secretを作り直してから`kubectl -n multica-agents rollout restart statefulset/agent-dev`を実行します。

### Googleログイン（Okta認証）

Google WorkspaceがOktaに認証を委譲している前提で、MulticaのGoogleログインを使います。Macの`make start`は対象外です。

1. Multicaをhttpsで公開する。hostは公開domain配下の名前にする（GoogleはIP addressや`.lan`などのredirect URIを登録できません）。DNSは社内向けで構いません
2. Google CloudでOAuth同意画面を「内部」にしてOAuth clientを作り、redirect URIに`https://<host>/auth/callback`を登録する
3. 機械アカウントはGoogle Workspaceのuserにする
4. client secretを登録する（引数やshellの履歴に残りません）

```bash
read -rs S && printf '{"stringData":{"GOOGLE_CLIENT_SECRET":"%s"}}' "$S" |
  kubectl -n multica patch secret multica-secrets --type merge --patch-file /dev/stdin; unset S
```

5. Helmのvaluesに足して`helm upgrade`し、`kubectl -n multica rollout restart deployment/multica-backend`を実行する

```yaml
backend:
  config:
    appUrl: https://<host>
    frontendOrigin: https://<host>
    googleClientId: <client ID>
    googleRedirectUri: https://<host>/auth/callback
    allowSignup: false
    allowedEmails: <ownerのemail>,<機械アカウントのemail>
```

この設定では、ownerと機械アカウント以外は招待された人だけが登録できます。招待は画面の「専用リンクをコピー」で渡せます。

**メールの確認コードとpasskeyによるログインは、まだ塞いでいません。** どちらもOktaを通りません。Multicaに無効にする設定はないため、Ingressで`/auth/send-code`、`/auth/verify-code`、`/auth/passkey/`、`/auth/two-factor/passkey`を遮断する必要があります。書き方はIngress controllerで変わります。

Oktaでaccountを止めても、発行済みのAPI token（機械アカウントを含む）とログイン中のsessionは残ります。退職者はMulticaのmemberからも削除します。

### k8sのDB

DBは公式Helm chart内蔵のPostgresを使い、dumpを手元のMacに保存します（release名とnamespaceが`multica`であることが前提）。

```bash
make backup TARGET=k8s    # backups/k8s/ に保存
make restore TARGET=k8s   # 最新のbackupに戻す。FILE= でも指定できる
```

定期実行は、deployに使うMacのcronに登録します。Macが止まっている間はbackupされません。

```cron
30 3 * * * cd $HOME/software-factory && TARGET=k8s ./scripts/backup.sh >> backups/backup-k8s.log 2>&1
```

chartのPVCは`helm uninstall`で削除されます。消す前にbackupを取ってください。添付ファイルとHelm側のSecretは、このbackupに含まれません。

Multicaのagentは特定の実行環境に紐づくため、replicaを増やしても負荷は分散しません。同時実行数を上げるか、役割ごとにStatefulSetを分けます。
