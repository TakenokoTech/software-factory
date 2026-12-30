# 検証状況と未決事項（2026-12-29）

## 確認できたこと

| 対象 | 方法 |
|---|---|
| Compose定義のhash、`multica`と`codex`の引数、tokenの標準入力渡し | 実物（tokenの受け手は偽server） |
| `restore`、`TARGET=k8s`のbackupとrestore | 実物のPostgres、代用のserviceと偽の`kubectl` |
| `start`、`login`、agentへの指示の反映、稼働確認、`backup`、agentからDBへ届かないこと | 代用imageと偽のMultica server（`.env`削減とRancher Desktop対応より前） |
| `.env`削減とRancher Desktop対応後の`start` | 偽の`docker`、`colima` |
| `protect`（CODEOWNERSの検査を含む） | 偽の`gh`。GitHubがこの設定で承認をどう扱うかは未確認 |
| UIでのログイン、招待、token作成、issueの割り当て、実物の`login.sh`と`agents.sh` | `.agents/skills/e2e/ui.sh`（v0.18.0をsourceからbuildしたserverとweb、実物の`multica`と`codex`）。Linuxのみ。`gh`と`git`は代用品 |
| start、login、agentへの指示の反映、network分離、backup、restore、protect | `.agents/skills/e2e/run.sh`（実物のDockerとPostgres、代用のMultica・Codex・`gh`）。Linuxのみ |
| `k8s-deploy` | 偽の`docker`、`kubectl`。manifestの生成は実物の`kubectl kustomize` |

## 未確認

1. Mac実機での`make start`
2. `agent/Dockerfile`のbuild
3. 本物のOpenAIとGitHubでの、issueからPRまでの通し（agentがissueを受け取るところまでは確認済み）
4. 実clusterでの`k8s/`
5. k8sの招待制とSMTPの設定（`docs/k8s.md`の手順は、v0.18.0のsourceとchartを読んで書いた。実物では未実施）

## 次にやること

1. Mac実機で`make start`を通す
2. `make login`、`make protect`のあと、機械アカウントの承認でmergeできないことを確かめ、試験用repoの小さなissueをPRまで通す
3. 業務repoをつなぐ前に、agentの外向き通信の扱いを決める

## 未解決の問題

- ログインはOktaを直接通らない（招待制のメール確認コード）。domain外の招待とpasskeyは、運用で守る
- code ownerが1人だと、その人のPRをmergeできない
- agentの外向き通信が無制限
- DBのchecksumとreplicaがない。backupの失敗は通知されない
- private repoがGitHub Freeの場合、branch protectionを設定できない可能性がある

## 決まっていないこと

- S3へのbackup: AWSかS3互換か、bucket、認証の渡し方
- registry: Docker Hubか社内か。private imageなら`imagePullSecrets`が要る
- cluster: 外向きのproxy、StorageClass、nodeのarchitecture

GitHubは`github.com`、agentはCodex、VMはColima（Rancher Desktopも可）を仮定している。
GitHub Enterprise Serverの場合は`login.sh`、`protect.sh`、NetworkPolicyが変わる。agentのテストにDockerが要る構成は未実装。
