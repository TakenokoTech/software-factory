// noodle-buttons.feature（日本語のGherkin）を実行する。書ける文はSTEPSにあるものだけ
// 使えるkeywordは、機能、シナリオ、前提、もし、ならば、かつ、しかし
const fs = require('fs');
const { execSync, spawn } = require('child_process');
const { chromium } = require('playwright');

const [work, bin, port, out] = process.argv.slice(2);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (what, f, ms = 8000) => {
  let last;
  for (const end = Date.now() + ms; Date.now() < end; await sleep(150)) {
    try { if ((last = await f()) === true) return; } catch (e) { last = e.message; }
  }
  throw new Error(`${what}（実際: ${last}）`);
};
const same = (got, want) => got === want || JSON.stringify(got);
const read = (f) => fs.readFileSync(f, 'utf8');

const SLOW = '終わらない作業が1件実行中';
const scenarios = read(`${__dirname}/noodle-buttons.feature`).split(/^\s*シナリオ: /m).slice(1).map((s) => {
  const [name, ...lines] = s.trim().split('\n').map((l) => l.trim()).filter((l) => l && !l.startsWith('#'));
  // 読めない行を黙って飛ばすと、確認が減っても合格になる
  const steps = lines.map((l) => l.match(/^(?:前提|もし|ならば|かつ|しかし) (.+)$/)?.[1] ?? l);
  return { name, slow: steps.includes(SLOW), steps };
});

// 「/…/」は正規表現、それ以外は完全一致
const text = (t) => (t.startsWith('/') && t.endsWith('/') ? new RegExp(t.slice(1, -1)) : t);
const find = ({ page }, t, side, nth) => {
  const name = text(t);
  const all = ['button', 'link', 'tab', 'switch']
    .map((r) => page.getByRole(r, { name, exact: true }))
    .reduce((a, b) => a.or(b), page.getByTitle(name, { exact: true }));
  const scoped = all.and(page.locator(side ? '.sidebar *' : ':not(.sidebar *)'));
  return nth ? scoped.nth(nth - 1) : scoped;
};
const shown = ({ page }, t) => page.getByText(text(t), { exact: true }).filter({ visible: true }).count();
const items = (c) => JSON.parse(read(`${c.repo}/.noodle/pending-review.json`)).items.map((i) => i.order_id);
const merged = (c) => execSync('git ls-tree --name-only HEAD', { cwd: c.repo, encoding: 'utf8' }).split('\n')
  .filter((f) => /^(add|sub|mul)\.js$/.test(f)).map((f) => f.slice(0, -3)).join(', ');
const running = async (c) => (await (await fetch(`${c.url}/api/snapshot`)).json()).active.filter((s) => s.task_key === 'execute');

const STEPS = [
  // 前提の環境はシナリオの開始時に作るので、ここでは確かめるだけ
  [/^add、sub、mulが承認待ち$/, (c) => until('承認待ちが違う', () => same(items(c).sort().join(), '1,2,3'))],
  [/^終わらない作業が1件実行中$/, (c) => until('実行中の作業がない', async () => (await running(c)).length === 1)],
  [/^実行中のagentの画面を開いている$/, async (c) => c.page.goto(`${c.url}/actor/${(await running(c))[0].id}`)],
  [/^"(\/\S*)" を開いている$/, (c, path) => c.page.goto(c.url + path)],
  [/^(左の )?(?:(\d+)つめの )?"(.+)" を押す$/, async (c, side, nth, t) => {
    await find(c, t, side, Number(nth)).click({ timeout: 8000 });
    c.pressed.add(t);
  }],
  [/^折りたたみ "(.+)" を開く$/, (c, t) => c.page.locator('summary', { hasText: text(t) }).click({ timeout: 8000 })],
  [/^"(.+)" に "(.+)" と入力する$/, (c, label, v) => c.page.getByLabel(label).fill(v, { timeout: 8000 })],
  [/^見出し "(.+)" が見える$/, (c, t) => c.page.getByRole('heading', { name: t, exact: true }).waitFor({ timeout: 8000 })],
  [/^"(.+)" が見える$/, (c, t) => until(`「${t}」が見えない`, async () => (await shown(c, t)) > 0)],
  [/^"(.+)" は見えない$/, (c, t) => until(`「${t}」が見える`, async () => (await shown(c, t)) === 0)],
  [/^"(.+)" は押せない$/, (c, t) => until(`「${t}」が押せる`, () => find(c, t).isDisabled())],
  [/^URLは "(\S+)"$/, (c, path) => until('URLが違う', () => same(c.page.url().slice(c.url.length), path))],
  [/^mergeされたのは "(.+)"$/, (c, want) => until('mergeが違う', () => same(merged(c), want))],
  [/^mergeされたものはない$/, (c) => until('mergeされた', () => same(merged(c), ''))],
  [/^承認待ちは "(.+)"$/, (c, want) => until('承認待ちが違う', () => same(items(c).map((i) => ['add', 'sub', 'mul'][i - 1]).join(', '), want))],
  [/^worktree "(\S+)" がある$/, (c, w) => until(`${w}がない`, () => fs.existsSync(`${c.repo}/.worktrees/${w}`))],
  [/^worktree "(\S+)" が消える$/, (c, w) => until(`${w}が残る`, () => !fs.existsSync(`${c.repo}/.worktrees/${w}`))],
  [/^clipboardに "(.+)" がある$/, (c, t) => until('clipboardにない', async () => (await c.page.evaluate(() => navigator.clipboard.readText())).includes(t))],
  [/^agentの記録に "(.+)" が残る$/, (c, t) => until('記録がない', () => execSync('cat .noodle/sessions/*/*.ndjson', { cwd: c.repo, encoding: 'utf8' }).includes(t))],
  [/^実行中の作業は(\d+)件$/, async (c, n) => {
    // 止まったものがすぐ起動し直されないことも見る
    await sleep(2000);
    await until('実行中の数が違う', async () => same(String((await running(c)).length), n));
  }],
];

const run = async (browser, s, i) => {
  const dir = `${work}/s${i}`;
  fs.cpSync(`${work}/work`, `${dir}/work`, { recursive: true });
  const c = { repo: `${dir}/work`, url: `http://localhost:${Number(port) + i * 10}`, pressed: new Set(), seen: new Set() };
  const toml = `${c.repo}/.noodle.toml`;
  fs.writeFileSync(toml, read(toml).replace(/port = \d+/, `port = ${Number(port) + i * 10}`));
  if (s.slow) fs.writeFileSync(`${c.repo}/todos.md`, '# Todos\n\n1. [ ] slow\n');
  const log = fs.openSync(`${dir}/noodle.log`, 'a');
  const noodle = spawn(bin, ['start'], { cwd: c.repo, detached: true, stdio: ['ignore', log, log] });
  const context = await browser.newContext({ viewport: { width: 1280, height: 760 }, permissions: ['clipboard-read', 'clipboard-write'] });
  c.page = await context.newPage();
  let step = '起動';
  try {
    await until('準備ができない', async () => (await fetch(`${c.url}/api/snapshot`)).ok && (s.slow ? (await running(c)).length === 1 : items(c).length === 3), 30000);
    for (step of s.steps) {
      const hit = STEPS.find(([re]) => re.test(step));
      if (!hit) throw new Error('この文は実行できない。STEPSにある形で書く');
      await hit[1](c, ...step.match(hit[0]).slice(1));
      for (const b of await c.page.locator('button:visible').allInnerTexts()) c.seen.add(b.trim().replace(/\s+/g, ' '));
    }
    step = '操作のエラー';
    await sleep(500);
    const ack = `${c.repo}/.noodle/control-ack.ndjson`;
    const failed = fs.existsSync(ack) ? read(ack).trim().split('\n').map((l) => JSON.parse(l)).filter((a) => a.status === 'error') : [];
    if (failed.length) throw new Error(failed.map((a) => `${a.action}: ${a.message}`).join(', '));
    return { s, c };
  } catch (e) {
    await c.page.screenshot({ path: `${dir}/failed.png` }).catch(() => {});
    return { s, c, error: `「${step}」${e.message.split('\n')[0]}（${dir}）` };
  } finally {
    await context.close();
    try { process.kill(-noodle.pid, 'SIGINT'); } catch {}
  }
};

(async () => {
  const browser = await chromium.launch();
  const results = [];
  const queue = scenarios.map((s, i) => [s, i]).filter(([s]) => s.name.includes(process.env.SCENARIO || ''));
  await Promise.all(Array.from({ length: 4 }, async () => {
    for (let next; (next = queue.shift()); ) {
      const [scenario, i] = next;
      let r = await run(browser, scenario, i);
      // Noodleは起動直後にbacklog-syncがsignalで打ち切られて終了することがまれにある（原因は未特定）
      if (r.error?.startsWith('「起動」') && /backlog\.sync.*signal/.test(read(`${work}/s${i}/noodle.log`))) {
        console.log(`  Noodleの起動に失敗したのでやり直す: ${scenario.name}`);
        r = await run(browser, scenario, i + 100);
      }
      results[i] = r;
    }
  }));
  await browser.close();
  const done = results.filter(Boolean);
  for (const r of done) console.log(`  ${r.error ? 'NG' : '✓'} ${r.s.name}${r.error ? `\n     ${r.error}` : ''}`);
  const pressed = done.flatMap((r) => [...r.c.pressed]).map((t) => text(t));
  const unpressed = [...new Set(done.flatMap((r) => [...r.c.seen]))]
    .filter((b) => b && !pressed.some((p) => (p instanceof RegExp ? p.test(b) : p === b)));
  console.log(`画面に出たが押していないボタン: ${unpressed.join(' / ') || 'なし'}`);
  const failed = done.some((r) => r.error) || !done.length;
  fs.writeFileSync(out, done.map((r) => `${r.error ? 'NG' : 'OK'} ${r.s.name} ${r.error || ''}`).join('\n') + '\n');
  console.log(`scenarios: ${failed ? 'NG' : 'OK'}`);
  process.exit(failed ? 1 : 0);
})();
