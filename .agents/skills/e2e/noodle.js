const fs = require('fs');
const { execSync, spawn } = require('child_process');
const { chromium } = require('playwright');

const [work, bin, port, out, commit] = process.argv.slice(2);
const repo = `${work}/work`;
const sh = (c) => execSync(c, { cwd: repo, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (f, ms = 10000) => {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(200)) {
    try { if (await f()) return true; } catch {}
  }
  return false;
};
const merged = () => ['add', 'sub', 'mul'].filter((n) => sh('git ls-tree --name-only HEAD').split('\n').includes(`${n}.js`)).join(',');
const pending = () => JSON.parse(fs.readFileSync(`${repo}/.noodle/pending-review.json`, 'utf8')).items.map((i) => i.order_id).sort().join(',');
const ref = (r) => sh(`git ls-remote origin ${r}`).split('\t')[0];

const steps = [];
const check = (name, ok) => {
  steps.push({ name, ok });
  console.log(`  ${ok ? '✓' : 'NG'} ${name}`);
  if (!ok) throw new Error(name);
};
let noodle;
const start = () => {
  const log = fs.openSync(`${work}/noodle.log`, 'a');
  noodle = spawn(bin, ['start'], { cwd: repo, detached: true, stdio: ['ignore', log, log] });
};
const stop = async () => {
  if (!noodle) return true;
  const exited = () => noodle.exitCode !== null || noodle.signalCode !== null;
  if (!exited()) process.kill(-noodle.pid, 'SIGINT');
  const ok = await until(exited);
  if (!ok) process.kill(-noodle.pid, 'SIGKILL');
  return ok;
};

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1280, height: 760 }, deviceScaleFactor: 2 });
  const graph = () => sh('git log --graph --oneline --decorate --all && git worktree list && git status --short').replaceAll(`${work}/`, '');
  const shot = async (id = '') => {
    await page.goto('about:blank');
    await page.goto(`http://localhost:${port}/reviews#${id}`);
    await page.waitForTimeout(1000);
    Object.assign(steps.at(-1), { graph: graph(), png: (await page.screenshot()).toString('base64') });
  };
  // patchを当てない標準の画面は英語
  const APPROVE = /^(承認してmerge|Approve & Merge)$/;
  const DISMISS = /^(承認しない|Dismiss Order)$/;
  const click = async (id, button) => {
    await page.getByRole('tab').nth(pending().split(',').indexOf(id)).click({ timeout: 2000 }).catch(() => {});
    await page.getByText(`${id}-0-execute`, { exact: true }).waitFor({ timeout: 5000 });
    await page.getByRole('button', { name: button }).click();
  };
  // 承認し、次の作業に切り替わってすぐ同じ場所をもう一度押す
  const approveTwice = async (id, next) => {
    await page.evaluate((text) => {
      const t = (window.tap = {});
      const o = new MutationObserver(() => {
        if (![...document.querySelectorAll('body *')].some((e) => !e.children.length && e.textContent === text)) return;
        o.disconnect();
        t.shown = performance.now();
        addEventListener('mousedown', (e) => { Object.assign(t, { pressed: performance.now(), x: e.clientX, y: e.clientY }); }, { capture: true, once: true });
      });
      o.observe(document.body, { childList: true, subtree: true, characterData: true });
    }, `${next}-0-execute`);
    await click(id, APPROVE);
    await page.waitForFunction(() => window.tap.shown, null, { polling: 10, timeout: 10000 });
    // 人の連打に近い間隔。直後すぎると、対策がなくても押せないことがある
    await page.waitForTimeout(150);
    await page.mouse.down();
    await page.mouse.up();
    // 遅いclickやボタンを外したclickを、防げたと数えない
    const tap = await page.evaluate(() => window.tap);
    const ms = Math.round(tap.pressed - tap.shown);
    if (!(ms < 400)) throw new Error(`2回目のclickが遅く、連打を確認できない（${ms}ms）`);
    if (pending().split(',').includes(next)) {
      const b = await page.getByRole('button', { name: APPROVE }).boundingBox();
      if (tap.x < b.x || tap.x > b.x + b.width || tap.y < b.y || tap.y > b.y + b.height) throw new Error('2回目のclickがボタンから外れ、連打を確認できない');
    }
    await sleep(2000);
  };

  let error;
  try {
    const main = ref('refs/heads/main');
    start();
    await until(() => pending() === '1,2,3' || merged() !== '', 30000);
    await sleep(2000);
    check('3件とも、承認するまでmergeされない', pending() === '1,2,3' && merged() === '');
    await shot();
    const seen = async (id, texts) => {
      await page.getByRole('tab').nth(pending().split(',').indexOf(id)).click();
      await page.getByText(`${id}-0-execute`, { exact: true }).waitFor({ timeout: 5000 });
      const text = await until(async () => { const t = await page.locator('.review-report').innerText(); return texts.every((x) => t.includes(x)); }, 5000);
      return text && !(await page.getByText('commitしていない変更があります').count());
    };
    check('承認画面に、addの証拠（条件、command、出力）が出て、差分は閉じている',
      await seen('1', ['頼んだこと', 'add(5, 3)が8になる', '$ node add.test.js', '5, 3 => 8']) && !(await page.locator('.diff-view').isVisible()));
    check('証拠のないmulには警告が出て、差分が開く', await seen('3', ['証拠がありません', 'module.exports = (a, b) => a * b']));
    await shot('3');
    await page.getByRole('tab').first().click();
    await approveTwice('1', '2');
    check('承認したaddがmergeされる', merged().startsWith('add') && !pending().includes('1'));
    check('承認を連打しても、次のsubはmergeされない', merged() === 'add' && pending() === '2,3');
    await shot();
    const stopped = await stop();
    start();
    await until(async () => (await fetch(`http://localhost:${port}/api/snapshot`)).ok);
    check('止めて再開しても承認待ちが残る', stopped && pending() === '2,3');
    await shot();
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await approveTwice('2', '3');
    check('続けて承認したsubもmergeされる', merged().startsWith('add,sub') && !pending().includes('2'));
    check('動きを減らす設定でも、連打で次のmulはmergeされない', merged() === 'add,sub' && pending() === '3');
    await shot();
    await click('3', DISMISS);
    await page.waitForTimeout(700);
    const kept = pending() === '3';
    await page.getByRole('button', { name: 'やめて破棄する' }).click();
    check('「承認しない」だけでは消えず、破棄するとmulはmergeされずworktreeが消える', kept && (await until(() => pending() === '' && !fs.existsSync(`${repo}/.worktrees/3-0-execute`))) && merged() === 'add,sub');
    await shot();
    check('handoffの下書きがcheckoutに残る', fs.readFileSync(`${repo}/.noodle/handoff/mul.md`, 'utf8').startsWith('# mulを作る'));
    check('checkoutに未commitの変更がない', sh('git status --porcelain') === '');
    sh('git push -q origin HEAD');
    check('pushでforkのtopicだけが進む', ref('refs/heads/ai/me/topic') === sh('git rev-parse HEAD') && ref('refs/heads/main') === main);
    Object.assign(steps.at(-1), { graph: sh('git ls-remote origin') });
  } catch (e) {
    error = e.message;
    if (steps.at(-1)?.ok !== false) steps.push({ name: error, ok: false });
    await shot().catch(() => {});
  } finally {
    await browser.close();
    await stop();
  }

  const esc = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const log = fs.readFileSync(`${work}/noodle.log`, 'utf8').split('\n').filter((l) => /WARN|ERRO/.test(l)).slice(0, 20).join('\n');
  fs.writeFileSync(out, `<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Noodle の e2e</title>
<style>
:root{color-scheme:light dark;--ok:#2a6b4a;--ng:#a5291f}
@media (prefers-color-scheme:dark){:root{--ok:#74c69a;--ng:#f08a80}}
body{font:15px/1.7 sans-serif;max-width:900px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:28px;margin:0}h2{font-size:17px;margin:36px 0 8px}
pre{overflow-x:auto;border:1px solid #8886;padding:12px;font-size:13px}
img{display:block;width:100%;height:auto}.ok{color:var(--ok)}.ng{color:var(--ng)}
</style></head><body>
<h1>Noodle: <span class="${error ? 'ng' : 'ok'}">${error ? '失敗' : '成功'}</span></h1>
<p>${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC。${process.env.NOODLE_BIN ? `Noodleは${esc(bin)}` : `Noodleは${commit.slice(0, 7)}のbuild`}。画面とgitは本物、Codexは代用品、GitHubは手元のbare repo。</p>
${steps.map((s) => `<h2><span class="${s.ok ? 'ok' : 'ng'}">${s.ok ? '合格' : '不合格'}</span> ${esc(s.name)}</h2>${s.graph ? `<pre>${esc(s.graph)}</pre>` : ''}${s.png ? `<img alt="Reviewsの画面" src="data:image/png;base64,${s.png}">` : ''}`).join('\n')}
${log ? `<h2>Noodleの警告</h2><pre>${esc(log)}</pre>` : ''}
</body></html>`);
  console.log(`report: ${out}`);
  if (error) console.log(`log: ${work}/noodle.log`);
  console.log(`noodle: ${error ? 'NG' : 'OK'}`);
  process.exit(error ? 1 : 0);
})();
