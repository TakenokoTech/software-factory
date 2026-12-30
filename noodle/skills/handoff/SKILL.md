---
name: handoff
description: 試行錯誤の結果を、チームへ渡すissueの下書きにする。
schedule: "backlogの項目が「handoff:」で始まるとき。その項目が指す作業がすべて終わってから、1回だけ"
---

# handoff

チームのagentが、この会話や手元のfileを見ずに着手できるissueの下書きを1つ書く。実装もcommitもしない。issueの作成は人が行う。

1. 対象の作業のcommit、差分、testの結果を読む
2. 下の形で書く。確かめていないことは「未確認」とし、推測で埋めない
3. token、社外秘の値、手元のpathを書かない
4. checkoutの`.noodle/handoff/`に保存する（worktreeの中に置くと消える）

```bash
dir=$(git rev-parse --path-format=absolute --git-common-dir)/../.noodle/handoff
mkdir -p "$dir" && cat > "$dir/<短い英語名>.md"
```

```markdown
# <issueのタイトル>

## 目的
<誰の何が、どう変わるか>

## 受け入れ条件
- <testで確かめられる条件>

## 分かったこと
- <試した方法、結果、採らなかった案と理由>

## 未確認
- <なければ「なし」>

## 参考の試作
branch `<ai/user名/topic>`、commit `<hash>`。参考にとどめ、最新のmainから受け入れ条件に沿って実装し直す。
```
