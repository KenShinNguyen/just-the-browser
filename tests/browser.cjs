// Check that a real Chrome, Brave or Edge accepts an installed profile and keeps DNS-over-HTTPS on.
// Usage: node tests/browser.cjs <browser binary> <policy file>
// Install the same settings for the browser first. Needs Node.js 22 or later.
const { spawn } = require('node:child_process');
const { mkdtempSync, readFileSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

const READ_POLICIES = `(async () => {
  const { addWebUiListener } = await import('chrome://resources/js/cr.js');
  return new Promise(resolve => {
    addWebUiListener('policies-updated', (names, values) => resolve(values));
    chrome.send('listenPoliciesUpdates');
  });
})()`;
const READ_DNS = `(async () => {
  const { sendWithPromise } = await import('chrome://resources/js/cr.js');
  return (await sendWithPromise('getSecureDnsSetting')).mode;
})()`;
// Edge has no getSecureDnsSetting. Its preference only counts when a policy enforces it,
// because it still says automatic when Edge turns DNS-over-HTTPS off by itself.
const READ_EDGE_DNS = `new Promise(resolve => {
  chrome.settingsPrivate.getPref('dns_over_https.mode', pref => {
    resolve(pref.enforcement === 'ENFORCED' ? pref.value : 'not set by policy');
  });
})`;

function timeout(ms, what) {
  return new Promise((_, reject) => setTimeout(reject, ms, new Error('Timed out: ' + what)).unref());
}

function connect(url) {
  const socket = new WebSocket(url);
  const pending = new Map();
  let last = 0;
  socket.onmessage = event => {
    const { id, result, error } = JSON.parse(event.data);
    if (!pending.has(id)) return;
    const { resolve, reject } = pending.get(id);
    pending.delete(id);
    if (error) reject(new Error(error.message));
    else resolve(result);
  };
  const send = (method, params, sessionId) => new Promise((resolve, reject) => {
    pending.set(++last, { resolve, reject });
    socket.send(JSON.stringify({ id: last, method, params, sessionId }));
  });
  return new Promise((resolve, reject) => {
    socket.onopen = () => resolve(send);
    socket.onerror = () => reject(new Error('Could not connect to the browser'));
  });
}

async function readPage(send, url, expression) {
  const { targetId } = await send('Target.createTarget', { url });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  for (let attempt = 0; attempt < 50; attempt++) {
    const { result } = await send('Runtime.evaluate',
      { expression: 'location.href + document.readyState' }, sessionId);
    // Edge shows chrome:// addresses as edge://.
    if (/^(chrome|edge):.*complete$/.test(result.value)) break;
    await new Promise(resolve => setTimeout(resolve, 200));
  }
  const { result, exceptionDetails } = await send('Runtime.evaluate',
    { expression, awaitPromise: true, returnByValue: true }, sessionId);
  if (exceptionDetails) throw new Error(url + ': ' + exceptionDetails.exception.description);
  return result.value;
}

function same(first, second) {
  return JSON.stringify(first) === JSON.stringify(second);
}

function problems(expected, sections, dns) {
  const found = Object.assign({}, ...Object.values(sections.policyGroups).map(section => section.policies));
  const errors = [];
  for (const [name, value] of Object.entries(expected)) {
    const policy = found[name];
    if (!policy) {
      errors.push(name + ': not loaded');
    } else if (policy.error) {
      errors.push(name + ': ' + policy.error);
    } else if (!same(policy.value, value)) {
      errors.push(name + ': the browser uses ' + JSON.stringify(policy.value));
    } else if (policy.deprecated) {
      console.log('::warning::' + name + ' is deprecated in this version');
    }
  }
  if (dns !== 'automatic') errors.push('DNS-over-HTTPS is ' + dns);
  return errors;
}

async function main([binary, file]) {
  if (!file) throw new Error('Usage: node tests/browser.cjs <browser binary> <policy file>');
  const expected = JSON.parse(readFileSync(file, 'utf8'));
  const profile = mkdtempSync(join(tmpdir(), 'jtb-browser-'));
  const args = ['--headless=new', '--remote-debugging-port=0', '--no-first-run', '--lang=en-US',
    '--user-data-dir=' + profile, 'about:blank'];
  if (process.getuid?.() === 0) args.unshift('--no-sandbox');
  // Some Linux packages start the browser from a wrapper script, so stop the whole process group.
  const group = process.platform !== 'win32';
  const browser = spawn(binary, args, { detached: group, stdio: ['ignore', 'ignore', 'pipe'] });
  const closed = new Promise(resolve => browser.on('close', resolve));
  try {
    const url = await Promise.race([timeout(30000, 'starting the browser'), new Promise((resolve, reject) => {
      let log = '';
      browser.on('error', reject);
      browser.on('close', () => reject(new Error('The browser stopped early:\n' + log)));
      browser.stderr.on('data', data => {
        log += data;
        const match = log.match(/DevTools listening on (ws:\S+)/);
        if (match) resolve(match[1]);
      });
    })]);
    const errors = await Promise.race([timeout(30000, 'reading settings'), (async () => {
      const send = await connect(url);
      const { product } = await send('Browser.getVersion');
      console.log(product + ', ' + file);
      const policies = await readPage(send, 'chrome://policy/', READ_POLICIES);
      const dns = product.startsWith('Edg/')
        ? await readPage(send, 'edge://settings', READ_EDGE_DNS)
        : await readPage(send, 'chrome://settings/security', READ_DNS);
      return problems(expected, policies, dns);
    })()]);
    if (errors.length) throw new Error(errors.join('\n'));
    console.log('Accepted ' + Object.keys(expected).length + ' settings and DNS-over-HTTPS stays on');
  } finally {
    try {
      if (group && browser.pid) process.kill(-browser.pid, 'SIGTERM');
      else browser.kill();
    } catch (error) {
      if (error.code !== 'ESRCH') throw error;
    }
    await closed;
    rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 500 });
  }
}

main(process.argv.slice(2)).then(() => process.exit(0), error => {
  console.error(error.message);
  process.exit(1);
});
