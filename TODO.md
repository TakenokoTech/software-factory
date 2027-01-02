# TODO

目標に足りないものだけを書く。確認済みと未確認の範囲は[docs/status.md](docs/status.md)。

## 次にやる

- [ ] 一言の依頼からPRまでを試す（chatで質問 → issue → PR）。local modelではまだ一度も試していない
- [ ] 失敗して終わったissueが分かるようにする。今は`in_progress`か`todo`のまま残る
- [ ] PRを直したときに、本文の証拠（testの結果など）も書き換える。今はpushするだけで、古いまま残る
- [ ] 止め方を利用者向けに書く。issueをcancelledにしてもCodexは動き続けるので、`multica issue cancel-task`を使う

## 確認が残っている

- [ ] 対象repoの`main`に`.factory/egress-allow`を置いた状態で、そのhostに接続できる（実物のGitHubでは「fileがない」場合だけ確認した）

業務repo、k8s、別のmodelは、使うと決めたときに考える。
