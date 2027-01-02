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
  agent -->|network: agents| egress
  agent --> openai[OpenAI API]
  agent --> github[社内のGitHub]
```

- `frontend`と`postgres`は`default`、`agent`は`agents`、`backend`は両方のnetworkに参加します。agentはDBに届きません
- `agent`の`agents` networkは外への経路がありません。`egress`が、GitHub、OpenAI（Ollamaを使う場合は`/v1/`だけ）と、対象のrepoの`main`にある`.factory/egress-allow`のhostを中継します。一覧は`token`が読み、`egress`に渡します（Macの構成だけ）
- `OLLAMA_MODEL`を指定すると、LLMはOpenAIの代わりにMac（VMの外）のOllama（`host.docker.internal:11434`）になります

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
  agent -->|443| internet[OpenAI API]
  agent -->|443・GH_CIDRのみ| ghes[社内のGitHub]
  mac[手元のMac] -->|make k8s-deploy| ma
  mac -->|make backup TARGET=k8s| postgres
```

`agent-dev`はNetworkPolicyで、受信をすべて拒否し、送信をDNS、`backend`の8080、private IP以外の443、社内のGitHub（`GH_CIDR`）の443に限ります。NetworkPolicyに対応していないCNIでは効きません。

## repoとbranch

```mermaid
flowchart LR
  subgraph AI[AI操作向けfork: agentはpushできる]
    D[ai/issue/ID]
    N[ai/user名/topic]
  end
  subgraph HU[人間レビュー向けrepo: agentはPRだけ]
    PR[PR] --> CI[CI] --> H[code ownerの承認] --> M[main]
  end
  A[Multicaのagent] -->|open-pr| D
  P[個人のNoodle] -->|"証拠を見て承認し、人がpush"| N
  D --> PR
  N --> PR
  P -->|"下書きを人が確認し make issue"| I[Multicaのissue] --> A
```

- agentは毎回、人間レビュー向けrepoの最新のmainから始めます。forkのmainは使わないので、同期は要りません
- 人間レビュー向けrepoから本体への反映は、今の運用のままで、このrepoの対象外です

## issueからmergeまで

```mermaid
sequenceDiagram
  actor U as 利用者
  participant M as Multica
  participant A as agent
  participant F as AI操作向けfork
  participant R as 人間レビュー向けrepo
  opt chatで依頼する
    U->>M: やりたいことを一言で伝える
    M->>U: agentの質問
    U->>M: 回答
    A->>M: backlogのissueを作る
    U->>M: 内容を読んで未着手にする
  end
  U->>M: issueをDeveloperに割り当てる
  A->>M: taskを受け取る
  A->>R: 最新のmainを取得
  A->>M: 変更方針と受け入れ条件をコメント
  alt 要件が曖昧
    A->>M: 質問を書いてBlockedにする
  else
    A->>F: open-prがai/issue/IDへpush
    A->>R: open-prがPRを作る
    A->>M: testの結果を残す
    U->>R: 承認してmerge（CI通過が必要）
  end
```

agentの手順は`agents/Developer.md`の指示で、強制ではありません。強制されるのは、agentに渡すtokenの権限とbranch protection（CIの通過と、CODEOWNERSに書いた人の承認）です。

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
  U->>S: make login（tokenとGitHub Appの秘密鍵）
  S->>A: tokenを標準入力で渡す
  Note over S,A: 秘密鍵はtoken containerに渡し、agentには1時間で切れるtokenだけが届く
  A->>M: agents/*.mdを反映
  U->>S: make protect
  S->>G: branch protectionとforkのrulesetを設定
```
