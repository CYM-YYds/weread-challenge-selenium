const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { spawnSync } = require('node:child_process');
const { recordSuccess, reportSuccess } = require('../src/reading-monitor');

test('only today\'s completed reading before 13:00 Shanghai cancels the reminder', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'weread-monitor-test-'));
  let requests = 0;
  const request = async (url, options) => {
    requests++;
    assert.equal(options.method, 'POST');
    assert.equal(options.body, 'reading-completed');
    return { ok: true };
  };
  try {
    fs.writeFileSync(path.join(dir, 'monitor.json'), JSON.stringify({ enabled: true, pingUrl: 'https://hc-ping.com/00000000-0000-0000-0000-000000000000' }));
    const now = new Date('2026-11-18T04:05:00Z');
    assert.equal(await reportSuccess(dir, { now, request }), 'outside-window');
    assert.equal(requests, 0, 'no completion must not emit a success signal');
    recordSuccess(dir, 5, new Date('2026-11-17T04:05:00Z'));
    assert.equal(await reportSuccess(dir, { now, request }), 'outside-window');
    assert.equal(requests, 0, 'yesterday must not cancel today');
    recordSuccess(dir, 5, now);
    assert.equal(await reportSuccess(dir, { now, request }), 'sent');
    assert.equal(requests, 1);
    assert.equal(await reportSuccess(dir, { now: new Date('2026-11-18T05:00:00Z'), request }), 'outside-window');
    assert.equal(requests, 1, '13:00 is outside the cancellation window');
    fs.writeFileSync(path.join(dir, 'reading-success.json'), '{invalid');
    assert.equal(await reportSuccess(dir, { now, request }), 'outside-window');
    assert.equal(requests, 1, 'corrupt state must not cancel the reminder');
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('delivery failure is visible and never prints the private monitoring URL', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'weread-monitor-test-'));
  try {
    const now = new Date('2026-11-18T04:05:00Z');
    recordSuccess(dir, 5, now);
    const pingUrl = 'https://hc-ping.com/00000000-0000-0000-0000-000000000000';
    fs.writeFileSync(path.join(dir, 'monitor.json'), JSON.stringify({ enabled: true, pingUrl }));
    await assert.rejects(reportSuccess(dir, { now, attempts: 1, request: async () => { throw new Error(pingUrl); } }), error => !error.message.includes(pingUrl) && error.message.includes('could not be delivered'));
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('a browser startup failure exits nonzero without recording reading success', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'weread-failure-test-'));
  const entry = path.resolve(__dirname, '../src/weread-challenge.js');
  const script = `
    const fs = require('node:fs');
    const Module = require('node:module');
    const path = require('node:path');
    const entry = ${JSON.stringify(entry)};
    const mod = new Module(entry, module);
    mod.filename = entry;
    mod.paths = Module._nodeModulePaths(path.dirname(entry));
    mod._compile(fs.readFileSync(entry, 'utf8') + '\\ncollectDiagnostics = async () => {}; sendBark = async () => false; startApiServer = () => {}; stopApiServer = () => {}; module.exports.runForTest = runMain;', entry);
    const webdriver = mod.require('selenium-webdriver');
    webdriver.Builder.prototype.build = async () => { throw new Error('simulated browser startup failure'); };
    mod.exports.setRuntimeConfigFromEnv({ WEREAD_DATA_DIR: ${JSON.stringify(dir)}, ENABLE_EMAIL: 'false', WEREAD_AGREE_TERMS: 'false' });
    mod.exports.runForTest();
  `;
  try {
    const result = spawnSync(process.execPath, ['-e', script], { cwd: dir, encoding: 'utf8', timeout: 15000 });
    assert.equal(result.error, undefined);
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stdout, /simulated browser startup failure/);
    assert.equal(fs.existsSync(path.join(dir, 'reading-success.json')), false);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
