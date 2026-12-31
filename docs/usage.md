# 頼み方

Multicaでagentに依頼し、質問に答え、GitHubでPRを承認します。agentは`Developer`の1つです。頼み方は2つあり、どちらもissueになります。

| 頼み方 | 向いている場合 |
|---|---|
| [chatで頼む](#chatで頼む) | 一言しか決まっていない。実装の前に内容を確かめたい |
| [issueで頼む](#1-依頼を作る) | 内容が決まっている |

ほかの画面の説明は[Multicaのほかの画面](multica-tabs.md)にあります。

```mermaid
sequenceDiagram
  actor H as 依頼者
  participant M as Multica
  participant D as Developer
  participant G as GitHub
  H->>M: 依頼を作る（担当者はDeveloper）
  M->>D: 開始
  D->>M: 決まらない点があれば質問
  H->>M: commentで回答
  D->>G: PRを作る
  D->>M: PRのURLをcomment
  H->>G: 証拠を確認して承認
```

## chatで頼む

対象のrepoを持つProjectを開きます。Projectの作成とrepoの登録は、管理者に頼んでください。

1. 「チャット」の「Lead Agent」で`Developer`を選びます。chatは自分だけに見えます。

![Lead AgentにDeveloperを選ぶ画面](images/chat-1-pick.png)

2. やりたいことを一言で送ります。agentが質問を返すので、答えます。

![agentの質問と回答](images/chat-2-answer.png)

3. agentがバックログのissueを作ります。まだ実装は始まりません。

![issueが作られたchat](images/chat-3-issue-created.png)

4. issueを開いて「目的」「受け入れ条件」「対象外」を読み、よければ「Todoに移動して開始」を押します。直したい点はchatに返します。

![Todoに移動して開始するボタン](images/chat-4-start.png)

この後は[2. 待つ](#2-待つ)に進みます。

- agentがchatでコードを書いた場合は、「コードは変えずにissueにしてください」と返します。これは指示であり、仕組みでは止まりません
- 管理者が[バックログの「自動開始」をオフ](../README.md#画面で行う設定ownerの権限が必要)にしていないと、issueを読む前に実装が始まります

## 1. 依頼を作る

最初に「Multica Projects」の案内が出たら、「あとで」を押します。

![「あとで」ボタン](images/00-intro.png)

「新規タスク」を押します。

![「新規タスク」ボタン](images/01-new.png)

1行目にやりたいことを書き、「担当者」で`Developer`を選んで「タスクを作成」を押します。

![担当者にDeveloperを選んだ作成画面](images/02-create.png)

一言でも頼めますが、次の2つを書くと質問が減り、結果も確認しやすくなります。

```
## 目的
なぜ必要か

## 受け入れ条件
- 何をすると、どうなれば完了か（実行して確かめられる形で）
```

状態は「未着手」のままにします。「バックログ」にすると、「未着手」にするまで始まりません（[管理者の設定](../README.md#画面で行う設定ownerの権限が必要)が済んでいる場合）。

## 2. 待つ

作業中は画面の上に「Developer が作業中」と出ます。着手前に、変えるfileとtestの方法がcommentされます。

止めるときは、赤枠の「停止」を押します。

![作業中の画面と停止ボタン](images/03-running.png)

## 3. 質問に答える

決まらない点があると、agentは質問を書いて「ブロック中」にします。下の欄に答えを書いて送ると、作業が再開します。

![質問への回答を書いた画面](images/04-answer.png)

## 4. PRを確認して承認する

PRのURLがcommentされたら、開きます。

![PRのURLがcommentされた画面](images/05-done.png)

GitHubで次を確認します。

1. 受け入れ条件ごとに、実行したcommandと出力があるか。「未確認」の条件はないか
2. 差分に、頼んでいないfileや、消したり弱めたりしたtestがないか
3. 承認してmergeする（CODEOWNERSの人だけ）

直してほしい点は、issueのcommentに書きます。担当が`Developer`のissueにcommentすると、agentがまた動きます。

---

画面はMultica v0.19.2のものです。agentのchatの返事、comment、作られたissue、状態は説明用に入れた例で、実際の文面は変わります。
