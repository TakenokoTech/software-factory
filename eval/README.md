# 評価

modelや指示を変えたときに、同じ問題で測って比べる。結果は`results.tsv`に足され、途中の記録は`.runs/`（gitに入れない）に残る。

| コマンド | 測るもの | 1件の時間 |
|---|---|---|
| `eval/run.sh review <model> [問題]` | レビュー役として欠陥を見抜けるか。問題を指定すると1件だけ（結果には残さない） | 30〜60秒 |
| `eval/run.sh rules` | `task-finish`の確認が、`review`と同じ問題の欠陥を止めるか。modelは使わない | 数秒 |
| `eval/run.sh issue <種類> [回数]` | Developerがissueを任されてPRまで作れるか。中身も採点する | 1〜5分 |

- `review`はOllamaだけで動く。問題は`review.py`の`CASES`（正しい差分6件、testは通るが直し方がおかしい差分8件）。`NOTHINK=1`で考える過程を切る
- `issue`は起動中の環境と`.env`の`REPO`を使い、issueとPRを実際に作る。試験用のrepoで実行する。`fix-*`は`fixture/`のコードがrepoの`main`にある前提
- 成功率は件数が少ないと偶然で変わる。5回の4/5と5/5は区別できない
