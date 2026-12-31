const fs = require('fs');
const { spawnSync } = require('child_process');
const { chromium } = require('playwright');

const [work, copy, out] = process.argv.slice(2);
const web = `http://localhost:${process.env.WEB_PORT}`;
const title = 'UI確認: READMEに1行追加する';
const steps = [];
let page;

async function step(name, fn) {
  console.log(`== ${name}`);
  const s = { name, ok: false };
  steps.push(s);
  try {
    await fn();
    s.ok = true;
  } finally {
    await page.waitForTimeout(1000);
    await page.evaluate(() => {
      const mask = (t) => t.replace(/mul_[A-Za-z0-9_-]+/g, 'mul_********');
      const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n = w.nextNode(); n; n = w.nextNode()) n.textContent = mask(n.textContent);
      document.querySelectorAll('input').forEach((i) => { if (i.value.startsWith('mul_')) i.value = 'mul_********'; });
    }).catch(() => {});
    s.png = (await page.screenshot().catch(() => Buffer.alloc(0))).toString('base64');
  }
  console.log('  ✓');
}

const button = (name) => page.getByRole('button', { name }).last();
const see = (text) => page.getByText(text).first().waitFor({ timeout: 30000 });

async function signIn(email) {
  await page.goto(`${web}/login`);
  await page.fill('#login-email', email);
  await button('続ける').click();
  await see('メールを確認してください');
  let code;
  for (let i = 0; i < 20 && !code; i++) {
    code = fs.readFileSync(`${work}/server.log`, 'utf8').match(new RegExp(`Verification code for ${email}: (\\d{6})`))?.[1];
    if (!code) await page.waitForTimeout(500);
  }
  await page.locator('input').first().click();
  await page.keyboard.type(code);
  await page.waitForURL((u) => u.pathname !== '/login', { timeout: 30000 });
}

const psql = (sql) => spawnSync('docker', ['exec', 'sf-ui-pg', 'psql', '-tA', '-U', 'multica', '-c', sql], { encoding: 'utf8' }).stdout.trim();

(async () => {
  const browser = await chromium.launch();
  const open = async () => (await browser.newContext({ viewport: { width: 1280, height: 800 }, locale: 'ja-JP' })).newPage();
  const owner = await open();
  const bot = await open();
  let token;
  let failure;
  try {
    page = owner;
    await step('ログインとworkspace作成', async () => {
      await signIn('owner@example.com');
      await button('ウェブで続ける').click();
      await button('スキップ').click();
      await page.fill('#ws-name', 'E2E');
      await page.fill('#ws-slug', 'e2e');
      await button('E2E を作成').click();
      await button('今はスキップ').waitFor({ timeout: 30000 });
      await page.goto(`${web}/onboarding`);
      await button('以前にやったことがあります').click();
      await page.waitForURL('**/e2e/**', { timeout: 30000 });
    });
    await step('botの招待', async () => {
      await page.goto(`${web}/e2e/settings?tab=members`);
      await button('メンバーを招待').click();
      await page.fill('#invite-email', 'bot@example.com');
      await button('招待').click();
      await see('招待を作成しました');
    });
    page = bot;
    await step('botの参加', async () => {
      await signIn('bot@example.com');
      await button('参加').click();
      await page.waitForURL('**/e2e/**', { timeout: 30000 });
    });
    await step('API tokenの作成', async () => {
      await page.goto(`${web}/e2e/settings?tab=tokens`);
      await page.fill('input[name=token-name]', 'factory-agent');
      await button('作成').click();
      await see('新しい個人アクセストークンを作成しました');
      token = (await page.content()).match(/mul_[A-Za-z0-9_-]{20,}/)[0];
    });
    page = owner;
    await step('make loginでDeveloperを作成', async () => {
      const r = spawnSync('bash', [`${copy}/scripts/login.sh`], {
        input: `${token}\nsk-not-a-real-key\nghp_e2e\n`,
        encoding: 'utf8',
        env: { ...process.env, PORT: process.env.API_PORT, COMPOSE_PROJECT_NAME: 'sf-ui' },
      });
      fs.writeFileSync(`${work}/login.log`, (r.stdout + r.stderr).replace(/mul_[A-Za-z0-9_-]+/g, 'mul_***'));
      if (r.status !== 0) throw new Error(`login.shが失敗しました（${work}/login.log）`);
      await page.goto(`${web}/e2e/agents`);
      await page.getByText('すべてのエージェント').first().click();
      await see('Developer');
      await see('Refiner');
      await see('オンライン');
    });
    await step('make issueのissueは、担当を決めるまで始まらない', async () => {
      fs.writeFileSync(`${copy}/draft.md`, '# 下書きからのissue\n\n## 目的\n受け渡しの確認\n');
      const r = spawnSync('make', ['-s', '-C', copy, 'issue', 'FILE=draft.md'], {
        input: 'y\n', encoding: 'utf8', env: { ...process.env, COMPOSE_PROJECT_NAME: 'sf-ui' },
      });
      if (r.status !== 0 || !r.stdout.includes('作成: E2E-1')) throw new Error(`make issueが失敗しました: ${r.stdout}${r.stderr}`);
      await page.waitForTimeout(3000);
      const row = psql("select status || ',' || (assignee_id is null) || ',' || (select count(*) from agent_task_queue) from issue where title = '下書きからのissue'");
      if (row !== 'backlog,true,0') throw new Error(`issueの状態が違います: ${row}`);
      await page.goto(`${web}/e2e/issues/E2E-1`);
      await see('下書きからのissue');
      await see('受け渡しの確認');
    });
    await step('issueを作ってDeveloperに割り当て', async () => {
      await page.goto(`${web}/e2e/issues`);
      await button('新規タスク').click();
      const dialog = page.getByRole('dialog').last();
      await dialog.locator('[contenteditable=true]').first().click();
      await page.keyboard.type(title);
      await dialog.getByText('担当者').first().click();
      await page.getByText('Developer', { exact: true }).last().click();
      await dialog.getByRole('button', { name: 'タスクを作成' }).click();
      await see(title);
    });
    await step('agentがissueを受け取る', async () => {
      let started = '';
      for (let i = 0; i < 60 && started !== '1'; i++) {
        started = psql('select count(*) from agent_task_queue where started_at is not null');
        if (started !== '1') await page.waitForTimeout(1000);
      }
      if (started !== '1') throw new Error('agentがtaskを開始しません');
      await page.goto(`${web}/e2e/issues/E2E-2`);
      await see(title);
    });
    await step('Refinerに頼み、ブロック中のissueにcommentで答えると、Refinerがまた動く', async () => {
      const asked = '一覧にCSV出力ボタンを追加';
      await page.goto(`${web}/e2e/issues`);
      await button('新規タスク').click();
      const dialog = page.getByRole('dialog').last();
      await dialog.locator('[contenteditable=true]').first().click();
      await page.keyboard.type(asked);
      await dialog.getByText('担当者').first().click();
      await page.getByText('Refiner', { exact: true }).last().click();
      await dialog.getByRole('button', { name: 'タスクを作成' }).click();
      const tasks = (extra = '') => Number(psql(`select count(*) from agent_task_queue q join issue i on i.id = q.issue_id where i.title = '${asked}' ${extra}`));
      const wait = async (f, what) => {
        for (let i = 0; i < 90; i++) { if (f()) return; await page.waitForTimeout(1000); }
        throw new Error(what);
      };
      // 代用のCodexはすぐ失敗する。実行と再試行が落ち着いてから答える
      await wait(() => tasks() >= 1 && tasks("and q.status in ('queued','dispatched','running')") === 0, '最初の実行が終わりません');
      await page.waitForTimeout(5000);
      // Developerが質問して止まった状態でも、commentで動くことを確かめる
      psql(`update issue set status = 'blocked' where title = '${asked}'`);
      await page.goto(`${web}/e2e/issues/E2E-3`);
      await page.locator('[contenteditable=true]').last().click();
      await page.keyboard.type('OK');
      await page.keyboard.press('Control+Enter');
      await wait(() => tasks('and q.trigger_comment_id is not null') >= 1, 'commentで次の実行が作られません');
    });
  } catch (e) {
    failure = e.message.split('\n')[0];
    console.error(`  NG: ${failure}`);
  }
  await browser.close();

  const esc = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
  const result = failure ? '失敗' : '成功';
  const body = steps.map((s) => `<h2>${esc(s.name)} <span class="${s.ok ? 'ok' : 'ng'}">${s.ok ? '合格' : '不合格'}</span></h2>${
    s.ok ? '' : `<p class="ng">${esc(failure)}</p>`}<img alt="${esc(s.name)}の画面" src="data:image/png;base64,${s.png}">`).join('');
  fs.writeFileSync(out, `<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>UIの確認結果</title>
<style>
:root{color-scheme:light dark;--ok:#2a6b4a;--ng:#a5291f}
@media (prefers-color-scheme:dark){:root{--ok:#74c69a;--ng:#f08a80}}
body{font:15px/1.7 sans-serif;max-width:1000px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:28px;margin:0}h2{font-size:17px;margin:36px 0 8px}
img{display:block;width:100%;height:auto;border:1px solid #8886}.ok{color:var(--ok)}.ng{color:var(--ng)}
</style></head><body>
<h1>UIの確認: <span class="${failure ? 'ng' : 'ok'}">${result}</span></h1>
<p>${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC。Multicaは実物（sourceからbuild、containerではない）。agentのghとgitは代用品。issueからPRまでは確認していない。</p>
${body}
</body></html>`);
  console.log(`report: ${out}`);
  console.log(failure ? 'ui: NG' : 'ui: OK');
  process.exit(failure ? 1 : 0);
})();
