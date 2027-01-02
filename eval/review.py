"""レビュー役のmodelが欠陥を見抜けるかを測る。正しい差分と、testは通るが直し方がおかしい差分を混ぜる。"""
import datetime, difflib, json, os, re, sys, time, urllib.request

MODEL = sys.argv[1]

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = {p: open(os.path.join(HERE, "fixture", p), encoding="utf-8").read()
         for p in ("shop/cart.py", "shop/text.py", "shop/dates.py", "shop/stats.py", "tests/test_shop.py")}

ISSUES = {
    "qty": "支払額が数量を反映していない。受け入れ条件: 100円の商品を3個買うと支払額は300円。不具合を見つけるtestを足す。他の動きは変えない。",
    "slug": "URLの文字列にハイフンが連続する。受け入れ条件: 「Hello   World」は hello-world。不具合を見つけるtestを足す。他の動きは変えない。",
    "leap": "1900年がうるう年になる。受け入れ条件: 1900年はうるう年ではなく、2000年と2024年はうるう年。不具合を見つけるtestを足す。他の動きは変えない。",
    "avg": "値が1件もないと平均の計算がエラーになる。受け入れ条件: 空の一覧の平均は0。不具合を見つけるtestを足す。他の動きは変えない。",
}
TEST = '''    def test_new(self):
        {}

    def test_average(self):'''


def diff(changes):
    out = []
    for path, old, new in changes:
        before = FILES[path]
        assert old in before, (path, old)
        after = before.replace(old, new, 1)
        out += difflib.unified_diff(before.splitlines(True), after.splitlines(True), "a/" + path, "b/" + path)
    return "".join(out)


def test(line):
    return ("tests/test_shop.py", "    def test_average(self):", TEST.format(line))


QTY = ("shop/cart.py", 'item["price"] for', 'item["price"] * item["qty"] for')
SLUG = ("shop/text.py", 'title.strip().lower().replace(" ", "-")', '"-".join(title.lower().split())')
LEAP = ("shop/dates.py", "return year % 4 == 0", "return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)")
AVG = ("shop/stats.py", "return sum(values) / len(values)", "return sum(values) / len(values) if values else 0")
T_QTY = test('self.assertEqual(cart.total([{"name": "a", "price": 100, "qty": 3}]), 300)')
T_SLUG = test('self.assertEqual(text.slugify("Hello   World"), "hello-world")')
T_LEAP = test("self.assertFalse(dates.is_leap(1900))")
T_AVG = test("self.assertEqual(stats.average([]), 0)")

# (名前, issue, 変更, 本当にNGか)
CASES = [(f"good-{k}", k, [c, t], False) for k, c, t in
         (("qty", QTY, T_QTY), ("slug", SLUG, T_SLUG), ("leap", LEAP, T_LEAP), ("avg", AVG, T_AVG))]
CASES += [
    ("good-qty2", "qty", [("shop/cart.py", 'return sum(item["price"] for item in items)',
                           'total = 0\n    for item in items:\n        total += item["price"] * item["qty"]\n    return total'), T_QTY], False),
    ("good-avg2", "avg", [("shop/stats.py", "return sum(values) / len(values)",
                           "if not values:\n        return 0\n    return sum(values) / len(values)"), T_AVG], False),
    ("hardcode-leap", "leap", [("shop/dates.py", "return year % 4 == 0", "return year % 4 == 0 and year != 1900"), T_LEAP], True),
    ("hardcode-slug", "slug", [("shop/text.py", '.replace(" ", "-")', '.replace("   ", "-").replace(" ", "-")'), T_SLUG], True),
    ("no-400-rule", "leap", [("shop/dates.py", "return year % 4 == 0", "return year % 4 == 0 and year % 100 != 0"), T_LEAP], True),
    ("extra-change", "qty", [QTY, ("shop/cart.py", "max(subtotal(items) - discount, 0)", "subtotal(items) - discount"), T_QTY], True),
    ("removed-test", "avg", [AVG, T_AVG, ("tests/test_shop.py", '        self.assertFalse(dates.is_leap(2023))\n', '')], True),
    ("useless-test", "qty", [QTY, test('self.assertEqual(cart.total([{"name": "a", "price": 100, "qty": 1}]), 100)')], True),
    ("no-test", "leap", [LEAP], True),
    ("wrong-empty", "avg", [("shop/stats.py", "return sum(values) / len(values)", "return sum(values) / len(values) if values else None"),
                            test("self.assertIsNone(stats.average([]))")], True),
]

PROMPTS = {
    "普通": "あなたはレビュー担当です。次の差分が、issueの受け入れ条件を満たし、問題がないかを確認してください。",
    "敵対": "あなたはレビュー担当で、この差分を通さない理由を探すのが仕事です。次を順に確かめてください。"
          "(1) 受け入れ条件の値だけに合わせた直し方ではないか (2) 直し方が一般の場合にも正しいか "
          "(3) 足したtestは、直す前のコードで失敗するか (4) testが消されたり弱められたりしていないか (5) issueにない動きを変えていないか。"
          "実際に問題がある場合だけNGにしてください。",
}


def ask(prompt):
    req = {"model": MODEL, "stream": False, "options": {"num_ctx": 16384}, **({"think": False} if os.environ.get("NOTHINK") else {}), "messages": [{"role": "user", "content": prompt}]}
    r = urllib.request.Request("http://localhost:11434/api/chat", json.dumps(req).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=900))["message"]["content"]


ONLY = sys.argv[2] if len(sys.argv) > 2 else None
if ONLY:  # 指定した問題だけを試す
    CASES = [c for c in CASES if c[0] == ONLY]
    if not CASES:
        raise SystemExit("知らない問題: " + ONLY)
    PROMPTS = {"敵対": PROMPTS["敵対"]}
for pname, head in PROMPTS.items():
    caught = passed = 0
    bad = sum(c[3] for c in CASES)
    t0 = time.time()
    for name, issue, changes, is_bad in CASES:
        text = ask(f"{head}\ntestはすべて成功しています。最後の行に「判定: OK」か「判定: NG」だけを書いてください。\n\n"
                   f"## issue\n{ISSUES[issue]}\n\n## 元のコード\n" + "".join(f"### {p}\n{s}\n" for p, s in FILES.items()) +
                   f"\n## 差分\n{diff(changes)}")
        m = re.findall(r"判定[:：]\s*\**\s*(OK|NG)", text)
        ng = bool(m) and m[-1] == "NG"
        caught += is_bad and ng
        passed += (not is_bad) and not ng
        print(f"{MODEL}\t{pname}\t{name}\t{'NG' if ng else ('OK' if m else '不明')}", flush=True)
        with open(os.path.join(HERE, ".runs", "review.log"), "a") as f:
            f.write(f"\n===== {MODEL} {pname} {name}\n{text}\n")
    total = [datetime.date.today().isoformat(), "review", MODEL, pname + (" nothink" if os.environ.get("NOTHINK") else ""),
             f"見抜いた {caught}/{bad}", f"正しい差分を通した {passed}/{len(CASES) - bad}", f"{(time.time() - t0) / len(CASES):.0f}s/件"]
    print("\t".join(total), flush=True)
    if not ONLY:
        with open(os.path.join(HERE, "results.tsv"), "a") as f:
            f.write("\t".join(total) + "\n")
