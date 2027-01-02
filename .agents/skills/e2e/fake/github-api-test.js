// 実物の agent/github-token を、代用のGitHub APIに向けて1回動かす。使い方: node github-api-test.js <github-tokenのpath>
const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const { execFile } = require('child_process');

const script = process.argv[2];
const { privateKey, publicKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const dir = fs.mkdtempSync(`${os.tmpdir()}/token-`);
fs.writeFileSync(`${dir}/key`, privateKey.export({ type: 'pkcs1', format: 'pem' }));

let requests = [];
const server = http.createServer((req, res) => {
  let body = '';
  req.on('data', (d) => { body += d; });
  req.on('end', () => {
    if (req.url.endsWith('/contents/.factory/egress-allow')) {
      requests.push(`${req.method} ${req.url} ${req.headers.authorization}`);
      res.end('registry.example\n');
      return;
    }
    const [h, p, s] = req.headers.authorization.replace('Bearer ', '').split('.');
    const ok = crypto.verify('RSA-SHA256', Buffer.from(`${h}.${p}`), publicKey, Buffer.from(s, 'base64url'))
      && JSON.parse(Buffer.from(p, 'base64url')).iss === '42';
    if (!ok) { res.writeHead(401).end('{}'); return; }
    requests.push(`${req.method} ${req.url} ${body}`);
    res.end(JSON.stringify(req.method === 'GET' ? { id: 7 } : { token: `t${requests.length}` }));
  });
});

function run(repo, fork) {
  requests = [];
  const env = { ...process.env, GH_HOST: 'x', REPO: repo, FORK_REPO: fork, GITHUB_APP_ID: '42',
    KEY_FILE: `${dir}/key`, TOKEN_DIR: dir, ALLOW_DIR: dir, GITHUB_API_URL: `http://127.0.0.1:${server.address().port}` };
  return new Promise((ok, ng) => execFile('node', [script, '--once'], { env }, (e, out, err) => (e ? ng(new Error(err)) : ok())));
}
const read = (f) => fs.readFileSync(`${dir}/${f}`, 'utf8');

server.listen(0, async () => {
  try {
    await run('o/target', 'o/target-ai');
    assert.deepStrictEqual(requests, [
      'GET /repos/o/target-ai/installation ',
      'POST /app/installations/7/access_tokens {"repositories":["target-ai"],"permissions":{"contents":"write"}}',
      'POST /app/installations/7/access_tokens {"repositories":["target","target-ai"],"permissions":{"contents":"read","pull_requests":"write"}}',
      'GET /repos/o/target/contents/.factory/egress-allow Bearer t3',
    ]);
    assert.strictEqual(read('allow'), 'registry.example\n');
    assert.strictEqual(read('write'), 't2');
    assert.strictEqual(read('pr'), 't3');
    await run('o/one', 'o/one');
    assert.strictEqual(requests[2], 'POST /app/installations/7/access_tokens {"repositories":["one"],"permissions":{"contents":"write","pull_requests":"write"}}');
    server.close();
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
});
