const fs = require('node:fs');
const path = require('node:path');

function shanghaiDate(now = new Date()) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' }).format(now);
}

function readSuccess(dataDir) {
  try {
    const record = JSON.parse(fs.readFileSync(path.join(dataDir, 'reading-success.json'), 'utf8'));
    return record.completedAt && record.date === shanghaiDate(new Date(record.completedAt)) ? record : null;
  } catch {
    return null;
  }
}

function recordSuccess(dataDir, duration, now = new Date()) {
  const record = { date: shanghaiDate(now), completedAt: now.toISOString(), durationMinutes: Number(duration) };
  fs.mkdirSync(dataDir, { recursive: true });
  const file = path.join(dataDir, 'reading-success.json');
  fs.writeFileSync(file + '.tmp', JSON.stringify(record, null, 2));
  fs.renameSync(file + '.tmp', file);
  return record;
}

async function reportSuccess(dataDir, { now = new Date(), request = fetch, attempts = 3 } = {}) {
  const record = readSuccess(dataDir);
  const hour = Number(new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Shanghai', hour: '2-digit', hourCycle: 'h23' }).format(now));
  // Yesterday's result and completions after the deadline cannot cancel today's alert.
  if (!record || record.date !== shanghaiDate(now) || hour >= 13) return 'outside-window';
  const configFile = path.join(dataDir, 'monitor.json');
  if (!fs.existsSync(configFile)) return 'not-configured';
  const config = JSON.parse(fs.readFileSync(configFile, 'utf8'));
  if (!config.enabled) return 'disabled';
  const url = new URL(config.pingUrl);
  if (url.protocol !== 'https:' || url.hostname !== 'hc-ping.com' || !/^\/[0-9a-f-]{36}\/?$/i.test(url.pathname) || url.search || url.hash || url.username || url.password) {
    throw new Error('Invalid monitoring URL configuration');
  }
  for (let attempt = 1; attempt <= attempts; attempt++) {
    try {
      const response = await request(url.href, { method: 'POST', body: 'reading-completed', redirect: 'error', signal: AbortSignal.timeout(10000) });
      if (!response.ok) throw new Error('Monitoring endpoint rejected success signal');
      return 'sent';
    } catch {
      if (attempt === attempts) throw new Error('Success signal could not be delivered; the remote reminder remains active');
      await new Promise(resolve => setTimeout(resolve, 1000));
    }
  }
}

module.exports = { shanghaiDate, readSuccess, recordSuccess, reportSuccess };
