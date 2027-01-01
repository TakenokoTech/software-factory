# ローカルLLMのagentを安定させるノウハウ

Developer（Multica + Codex + Ollama）にissueからPRまで任せるときに分かったこと。各回の記録は[status.md](status.md)。

## 設定

- **contextの大きさは両側で揃える。** Ollamaだけを32768にすると、Codexは約26万tokenと見なして会話を縮めない。`.env`の`OLLAMA_CONTEXT`（既定32768）を`model_context_window`に書いている
- **`ollama ps`のsizeは実際の使用量と限らない。** 同じ`gemma4`でも、`llama.cpp`版はfileのまま読む分が表示に含まれない（表示3.4GB）。`MLX`版は全部をmemoryに持つ（表示9.4GB）
- **`latest`の中身は差し替わる。** 取り直す前に`ollama cp <model> <別名>`で残す

## 指示

- Multicaは毎回、約3万文字の指示（`AGENTS.md`）を足す。自分の指示はその数%になる
- Multicaが実行ごとに送る文面には「checkoutコマンドを直接使う」とあり、指示書と食い違うと文面のほうに従った
- 指示の禁止（`git push`など）は、実行を止めない

## コマンド

- `cd`は次のコマンドに引き継がれない。folderを覚えさせる指示より、コマンド側が場所を覚える
- agentはコマンドを端末（tty）で実行することがある。標準入力を読むコマンドは入力を待ち続ける
- 長い`echo`で本文を組み立てると、引用符の間違いで止まるか、内容が抜ける
- エラーに「次にこう実行する」と書くと、直して実行し直せることが多い

## 試した条件と成功率（`gemma4` MLX版、context 32768）

ファイルを1つ足すissue。成功は、依頼どおりの変更だけを持つPRができたこと。回数が少ないので、近い数字の差は偶然かもしれない。

| 条件（上から順に足した） | 成功 |
|---|---|
| Multicaの指示が全文 | 0/1 |
| 指示を最小限にする（`runtime_brief: minimal`） | 1/6 |
| Codexを「許可を確認しない」（`approval_policy = "never"`） | 3/9 |
| 指示に「toolには`cmd`だけ渡す」「`multica`を前に付けない」 | 5/8 |

- 指示を最小限にすると、最初の入力は約14500tokenから約7700tokenになった。状態の更新などの指示も消えるので、コマンド側で行う
- `justification`の書き損じは、許可を確認しない設定にしても残り、指示の1行で減った。最初のコマンドがこれで失敗すると、手順を飛ばしやすい
- 失敗した回の多くは「完了した」と報告した

## 指示や設定を速く比べる

issueを任せると1回に数分かかる。実際の実行記録を途中まで送り直し、次の一手だけを採点すると1回約20秒で比べられる。

- 記録の`response_item`だけではCodex本体の指示（約1.7万文字）が抜ける。抜けると結果が大きくずれる
- 実行ごとに違うfolder名を揃えると、入力の前半の処理が使い回されて速くなる
- まず実際の記録の正解率と合うかを確かめる。最後はissueを任せて確かめる

絞り込みの結果（`task-start`の直前と直後、各12件。`gemma4` MLX版）:

| 条件 | 正解 |
|---|---|
| 変更なし | 17/24 |
| temperature 0.3（既定は1） | 23/24 |
| 具体例で示す短い指示 | 22/24 |
| 手順を英語で書く | 22/24 |
| toolの定義から`justification`を除く | 20/24 |
| 「文章を書かず実行する」を足す | 18/24 |
| 考えさせない（`reasoning.effort: none`） | 16/24（速くはなる） |

## 今の構成と結果

- model: `gemma4`（MLX版）、context 32768、temperature 0.3。temperatureはCodexから指定できないので、Modelfileで作った別名のmodelを使う
  ```
  FROM gemma4
  PARAMETER num_ctx 32768
  PARAMETER temperature 0.3
  ```
- 指示: [agents/Developer.md](../agents/Developer.md)。短くし、toolの呼び出しを具体例で示す
- コマンド: `task-start`と`task-finish`。よくある失敗はscriptで防ぐか、直し方を表示して差し戻す
- issueを実際に任せた結果（2027-01-01）: 13/15（追加5/5、追記4/5、scriptとtestの作成4/5）。失敗は、行がつながって差し戻されたあと直せなかった1回と、何も実行せずに終わった1回。前者は`task-finish`が改行を補うように直し、追記だけ5回やり直して5/5

## 残っている課題

- 何も実行せずに終わる回がある。指示では防げていないので、PRがないまま終わったら自動で任せ直す仕組みが要る
- 試したのはファイルの追加と追記、小さなscriptの作成だけ。既存のコードの修正は未確認
- 失敗して終わったissueは`in_progress`か`todo`のまま残る

## 調べ方

agentのcontainerの`~/multica_workspaces_container/*/fact-<番号>-*/codex-home/sessions/`に、modelに渡った全文と、実行したコマンドと結果が残る。「できた」という報告は信じず、GitHubのPRで確かめる。
