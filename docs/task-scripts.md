# 案: 決まった手順をscriptにする

状態: **実装済み。** 作ったあとに足した動き（testの失敗の差し戻し、改行の補完など）は[agent-tuning.md](agent-tuning.md)と`agent/task-finish`。

## 目的

modelにはファイルの変更だけをさせ、取得、test、証拠、commit、PRはscriptが行う。modelの出来によらず、PRに証拠が残るようにする。

## 理由

issueからPRまでの試行（[status.md](status.md)）では、repoの取得を飛ばす、`cd`が引き継がれずfolderを間違える、本文のfileを作れない、という失敗が多かった。PRができた回も、本文の中身はmodelの書き方しだいだった。

## 形

Developerが実行するcommandは2つにする。

| command | することは |
|---|---|
| `task-start` | `multica repo checkout`を実行し、変更するfolderを表示する。repoのURLは設定済みの`factory.repo`を使うので、引数はない |
| `task-finish <issue ID> "<タイトル>"` | commit、test、証拠の作成、`open-pr`、issueへのコメント、statusを`in_review`にする |

指示（`agents/Developer.md`）は「`task-start` → 表示されたfolderのファイルを変更 → `task-finish`」の3手順になる。

`task-finish`の動き:

1. `task-start`が控えたfolderに自分で移る。modelがどこで実行してもよい
2. 変更がなければ、何もせずに理由を表示して止まる
3. `git add -A`してcommitする
4. 対象repoに`.factory/check`があれば実行する。なければ「testなし」と書く
5. 変更したfileの一覧、`git diff`、4のcommandと出力と終了codeを、repoの外のfileに書く
6. `open-pr`に5を渡す。testが失敗してもPRは作り、本文の先頭に「失敗」と書く

## できないこと、注意

- 受け入れ条件を満たしたかは、scriptには分からない。人がPRの差分を見て判断する
- `.factory/check`はagentも書き換えられる。mergeの条件は、これまでどおりGitHubのCIと人の承認にする。`.factory/`はCODEOWNERSの確認対象なので、変更はPRに現れる
- `git add -A`は、modelが作った余分なfileも入れる。5の一覧で人が気づけるようにする
- modelが`task-start`を飛ばす可能性は残る。その場合`task-finish`は実行方法を表示して止まる

## 採らない案

agentの起動前後をscriptで包み、modelにcommandを一切実行させない形。Multicaの実行の仕組みに手を入れる必要があり、「Multicaを作り直さない」という方針に合わない。

## 作るときの作業

- `agent/task-start`、`agent/task-finish`を追加し、imageに入れる
- `agents/Developer.md`を3手順に直す
- `.agents/skills/e2e/run.sh`に、成功、変更なし、test失敗の確認を足す
- 試験用repoで、同じissueを数回任せて、PRができる割合と本文を比べる
