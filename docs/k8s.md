# k8sで動かす

commandはrepoのrootで実行します。構成は[architecture.md](architecture.md)を参照してください。

## 初回の準備と deploy

初回だけ行う準備です。

1. serverを公式Helm chartで入れる（[手順](https://github.com/multica-ai/multica/blob/main/SELF_HOSTING.md#kubernetes-deployment-alternative)）。release名とnamespaceは`multica`にする
2. `docker login`でregistryにログインする
3. namespaceとsecretを作る。tokenのファイルは末尾に改行を入れない

```bash
kubectl create namespace multica-agents
kubectl -n multica-agents create secret generic agent-dev \
  --from-file=multica=k8s/multica.token --from-file=openai=k8s/openai.token \
  --from-file=github-app-key=k8s/github-app.pem
```

GitHubは[READMEの手順](../README.md#github-appを作る)でAppを作ります。秘密鍵はSecretに入れ、podの中の`token` containerにだけ渡します。keychainは使いません。Secretを作ったら、`k8s/github-app.pem`は削除して構いません。

deploy:

```bash
make k8s-deploy
```

初回はApp IDとGitHubのIPも聞かれます（例: `10.1.2.3/32`）。agentはprivate IPへの通信を止めてあるので、ここで指定したIPの443だけを許可します。IPが変わったら`.env`の`GH_CIDR`を直してdeployし直します。

差分を表示して確認したあと、imageをbuildしてpushし（tagはcommit ID）、適用して`agents/*.md`を反映します。戻すときは、前のcommitをcheckoutして同じcommandを実行します。nodeがarm64なら`PLATFORM=linux/arm64`を付けます。

tokenを更新するときは、secretを作り直してから`kubectl -n multica-agents rollout restart statefulset/agent-dev`を実行します。

## ログイン（招待制のメール確認コード）

確認コードは会社のメールに届くので、受け取るにはGoogle Workspace（Okta）の認証が要ります。登録できるのは、ownerと機械アカウント、招待された人だけです。

1. SMTPの接続先を登録する。chartのvaluesに項目がないので、Secretに入れます（passwordは引数やshellの履歴に残りません）

```bash
kubectl -n multica patch secret multica-secrets --type merge \
  -p '{"stringData":{"SMTP_HOST":"<host>","SMTP_PORT":"587","SMTP_USERNAME":"<user>","SMTP_FROM_EMAIL":"<送信元>"}}'
read -rs S && printf %s "$S" | jq -Rs '{stringData:{SMTP_PASSWORD:.}}' |
  kubectl -n multica patch secret multica-secrets --type merge --patch-file /dev/stdin; unset S
```

2. Helmのvaluesに足して`helm upgrade`し、`kubectl -n multica rollout restart deployment/multica-backend`を実行する

```yaml
backend:
  config:
    appUrl: http://<host>
    frontendOrigin: http://<host>
    allowSignup: false
    allowedEmails: <ownerのemail>,<機械アカウントのemail>
```

招待制が制限するのは新規登録だけなので、次は運用で守ります。

- 招待は会社のdomainのemailだけにする。domain外も招待でき、そのaccountはOktaを通りません
- 退職・異動のときはMulticaのmemberから削除する。Oktaで止めても、passkey、API token、ログイン中のsessionは残ります

## k8sのDB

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
