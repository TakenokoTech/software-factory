# 頼み方

一言で頼んで、質問に答えます。要件は`Refiner`が質問しながらまとめ、`Developer`が実装します。承認はGitHubで行います。Multicaのほかのメニューや機能は使わなくて構いません。

```mermaid
sequenceDiagram
  actor H as 依頼者
  participant R as Refiner
  participant D as Developer
  H->>R: 「CSV出力ボタンを追加」
  R->>H: 質問（番号と答えの案つき）
  H->>R: 回答、または「OK」
  R->>H: 依頼内容（目的、受け入れ条件、対象外）
  H->>D: 読んでから、担当をDeveloperに変える
  D->>H: PR
```

## 1. 頼む

1. Multicaで「新規タスク」を押す
2. やりたいことを書く。一言で構わない（例: 一覧にCSV出力ボタンを追加）
3. 「担当者」で`Refiner`を選び、「タスクを作成」を押す

状態が「バックログ」だと始まりません。「未着手」にすると始まります。

## 2. 質問に答える

`Refiner`の質問にcommentで答えます。案のとおりなら「OK」だけで構いません。
「依頼内容」がcommentされたら読み、直す点があればcommentします。よければ「担当者」を`Developer`に変えます。

書くことがはっきりしているときは、最初から`Developer`に頼んでも構いません。その場合は目的と受け入れ条件を書きます。

## 3. 待つ、答える

| 状態 | すること |
|---|---|
| 進行中 | 待つ。agentは着手前に、変えるfileとtestの方法をcommentする |
| ブロック中 | agentの質問にcommentで答える |
| PRのURLがcommentされた | 4へ進む |

担当が`Developer`のissueにcommentすると、agentがまた動きます。

## 4. 承認する

PRはGitHubで確認します。

1. 受け入れ条件ごとに、実行したcommandと出力があるか。「未確認」の条件はないか
2. 差分に、頼んでいないfileや、消したり弱めたりしたtestがないか
3. 承認してmergeする（CODEOWNERSの人だけ）

直してほしい点は、issueのcommentに書きます。

## 止める

issueの画面で、実行中のagentの「停止」（または「実行をキャンセル」）を押します。
