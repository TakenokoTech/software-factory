# TODO

2027-01-02時点。上の節ほど先にやる。確認済みの内容は[docs/status.md](docs/status.md)、model調整の経緯は[docs/agent-tuning.md](docs/agent-tuning.md)。

## 業務repoをつなぐ前

- [ ] agentの外向き通信を制限する（Macは無制限。k8sはNetworkPolicyだけ）
- [ ] Noodleの`/api/control`に認証とOriginの確認がない（`curl`でmergeできる）。直すか、使わない（引き継ぎ時の指摘、未修正）
- [ ] CIを本物にする。`make protect`が足すのは必ず成功する仮のCI。試験用repoも仮のまま
- [ ] code ownerが1人の場合の運用を決める。本人が作ったPRはmergeできない。CIの定義はagentに変える権限がない
- [ ] Wi-Fiへの公開（`WEB_BIND=0.0.0.0`、HTTP）を続けるか決める。外のWi-Fiでは閉じる

## 目標のうち、まだ確かめていないもの

- [ ] 一言の依頼からPRまで（chatで質問 → issue → PR）。local modelではchatを一度も試していない
- [ ] 状態が分かる: 失敗して終わったissueが`in_progress`か`todo`のまま残る
- [ ] 止められる: issueをcancelledにしてもCodexは動き続ける。`multica issue cancel-task`を使う手順を利用者向けに書く
- [ ] スマートフォンからの表示とログイン

## 成功率と品質

- [ ] PRがないまま終わったissueを自動で任せ直す（何もせず終了、誤った「完了」報告）。回数の上限を付ける
- [ ] issueの雛形で、具体例を2つ以上書かせる（受け入れ条件の値に合わせただけの直しを防ぐ。効果は未確認）
- [ ] 大きなrepo、複数ファイル、Python以外で測る
- [ ] ファイル追加、追記、script作成を、今の版で測り直す
- [ ] 各条件の回数を増やす（今は3〜5回）
- [ ] レビュー役: `gemma4`は欠陥の半分を見逃す。使うならコメントだけにする

## 記録と確認

- [ ] `docs/status.md`の「未確認」「次にやること」が古い（GitHub AppでのloginとPR作成は確認済み）
- [ ] `docs/architecture.md`に`task-start`、`task-red`、`task-finish`の流れがない
- [ ] `shellcheck`（未導入）、`ui.sh`、`noodle.sh`を、最近の変更のあとに実行していない
- [ ] `eval/results.tsv`は実行のたびに増える。commitする単位を決める

## 他の環境

- [ ] k8s: 実clusterで未確認。Ollamaは使えず、GitHub Appのsidecarも実物では未確認
- [ ] 社内のGitHub Enterprise Serverでのfork間のPR、ruleset、CI
- [ ] OpenAIのmodelでのissueからPRまで

## このMacの制約

- [ ] memoryが16GBで、`gemma4:12b`は使えない。良いmodelを使うなら別のマシンかAPI（codeが外に出る）
- [ ] VMは2GB。確認したのは小さなrepoだけで、buildが重いrepoや他のcontainerを使うときは増やす
