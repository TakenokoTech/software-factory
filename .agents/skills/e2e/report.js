const fs = require('fs');
const [log, out, rc, commit] = process.argv.slice(2);
const esc = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const noise = /^\s*(#\d+ |#\d+$|(Container|Image|Network|Volume) )/;

const steps = [];
for (const line of fs.readFileSync(log, 'utf8').replace(/\x1b\[[0-9;]*m/g, '').split('\n')) {
  if (line.startsWith('== ')) steps.push({ name: line.slice(3), lines: [] });
  else if (steps.length && line.trim() && !noise.test(line)) steps.at(-1).lines.push(line);
}
steps.forEach((s, i) => { s.ok = rc === '0' || i < steps.length - 1; });

const term = (s) => `<div style="background:#14181c;color:#d8dee4;font:13px/1.6 ui-monospace,monospace;padding:14px 16px;width:868px;white-space:pre-wrap;overflow-wrap:anywhere">${
  s.lines.map((l) => `<div style="color:${/✓|e2e: OK/.test(l) ? '#7ee2a8' : /NG|エラー|ERROR/.test(l) ? '#ff9a90' : 'inherit'}">${esc(l)}</div>`).join('')}</div>`;

async function shoot() {
  let browser;
  try {
    browser = await require('playwright').chromium.launch();
  } catch (e) {
    console.error(`screenshotなしでreportを作ります: ${e.message.split('\n')[0]}`);
    return;
  }
  const page = await browser.newPage({ viewport: { width: 900, height: 600 }, deviceScaleFactor: 2 });
  for (const s of steps) {
    await page.setContent(`<body style="margin:0">${term(s)}</body>`);
    s.png = (await page.locator('body > div').screenshot()).toString('base64');
  }
  await browser.close();
}

shoot().then(() => {
  const result = rc === '0' ? '成功' : '失敗';
  const rows = steps.map((s, i) => `<tr><td><a href="#s${i}">${esc(s.name)}</a></td><td class="${s.ok ? 'ok' : 'ng'}">${s.ok ? '合格' : '不合格'}</td></tr>`).join('');
  const shots = steps.map((s, i) => `<h2 id="s${i}">${esc(s.name)} <span class="${s.ok ? 'ok' : 'ng'}">${s.ok ? '合格' : '不合格'}</span></h2>${
    s.png ? `<img alt="${esc(s.lines.join('\n')).replace(/"/g, '&quot;')}" src="data:image/png;base64,${s.png}">` : term(s)}`).join('');
  fs.writeFileSync(out, `<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>e2e の実行結果</title>
<style>
:root{color-scheme:light dark;--ok:#2a6b4a;--ng:#a5291f}
@media (prefers-color-scheme:dark){:root{--ok:#74c69a;--ng:#f08a80}}
body{font:15px/1.7 sans-serif;max-width:900px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:28px;margin:0}h2{font-size:17px;margin:36px 0 8px}
table{border-collapse:collapse}td{padding:4px 20px 4px 0;border-bottom:1px solid #8886}
img{display:block;width:100%;height:auto}.ok{color:var(--ok)}.ng{color:var(--ng)}
</style></head><body>
<h1>e2e: <span class="${rc === '0' ? 'ok' : 'ng'}">${result}</span></h1>
<p>${esc(new Date().toISOString().slice(0, 16).replace('T', ' '))} UTC、commit ${esc(commit)}。Multica、Codex、gh、git は代用品。画像は実行 log を描画したもの。</p>
<table>${rows}</table>${shots}
</body></html>`);
  console.log(`report: ${out}`);
});
