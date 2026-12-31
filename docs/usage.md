# 頼み方

Multicaに依頼を書き、agentの質問に答え、GitHubでPRを承認します。agentは`Developer`の1つです。ほかのメニューや機能は使わなくて構いません。ほかの画面の説明は[Multicaのほかの画面](multica-tabs.md)にあります。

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

## 1. 依頼を作る

最初に「Multica Projects」の案内が出たら、「あとで」を押します。このチームではProjectsを使いません。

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

画面はMultica v0.19.2のものです。agentのcommentと状態は説明用に作った例で、実際の文面は変わります。
