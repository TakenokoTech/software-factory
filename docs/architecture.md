# 構成と処理の流れ

## Mac（Docker Compose）

```mermaid
flowchart LR
  user[利用者のbrowser] -->|127.0.0.1:3000| frontend
  subgraph vm[ColimaまたはRancher DesktopのVM]
    frontend
    backend
    postgres[(Postgres)]
    agent[agent<br>multica daemon + Codex CLI]
  end
  frontend -->|network: default| backend
  backend -->|network: default| postgres
  agent -->|network: agents<br>backend:8080| backend
  agent --> openai[OpenAI API]
  agent --> github[GitHub]
```

- `frontend`と`postgres`は`default`、`agent`は`agents`、`backend`は両方のnetworkに参加します。agentはDBに届きません
- agentの外向き通信は制限していません

## k8s（社内オンプレ）

```mermaid
flowchart LR
  user[利用者のbrowser] --> ingress[Ingress]
  subgraph multica[namespace: multica（公式Helm chart）]
    frontend
    backend
    postgres[(Postgres)]
  end
  subgraph ma[namespace: multica-agents（このrepo）]
    agent[StatefulSet agent-dev]
    secret[/Secret agent-dev/]
  end
  ingress --> frontend
  ingress --> backend
  frontend --> backend
  backend --> postgres
  backend --> smtp[SMTP]
  secret --> agent
  agent -->|8080| backend
  agent -->|443| internet[OpenAI API / GitHub]
  mac[手元のMac] -->|make k8s-deploy| ma
  mac -->|make backup TARGET=k8s| postgres
```

`agent-dev`はNetworkPolicyで、受信をすべて拒否し、送信をDNS、`backend`の8080、private IP以外の443に限ります。NetworkPolicyに対応していないCNIでは効きません。

## issueからmergeまで

```mermaid
sequenceDiagram
  actor U as 利用者
  participant M as Multica
  participant A as agent
  participant G as GitHub
  U->>M: issueをDeveloperに割り当てる
  A->>M: taskを受け取る
  A->>M: 変更方針と受け入れ条件をコメント
  alt 要件が曖昧
    A->>M: 質問を書いてBlockedにする
  else
    A->>G: branchをpushしてPRを作る
    A->>M: testの結果を残す
    U->>G: 承認してmerge（CI通過が必要）
  end
```

agentの手順は`agents/Developer.md`の指示で、強制ではありません。強制されるのはGitHubのbranch protection（CIの通過と、CODEOWNERSに書いた人の承認）です。

## セットアップ

```mermaid
sequenceDiagram
  actor U as 利用者
  participant S as scripts
  participant A as agent
  participant M as Multica
  participant G as GitHub
  U->>S: make start
  S->>M: serverを起動
  U->>S: make login（機械アカウントのtoken）
  S->>A: tokenを標準入力で渡す
  A->>M: agents/*.mdを反映
  U->>S: make protect
  S->>G: branch protectionを設定
```
