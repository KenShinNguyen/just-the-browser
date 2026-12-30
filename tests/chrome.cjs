// Check that a real Chrome accepts an installed profile and keeps DNS-over-HTTPS on.
// Usage: node tests/chrome.cjs <chrome binary> <policy file>
// Install the file in Chrome's managed policy folder first. Needs Node.js 22 or later.
const { spawn } = require('node:child_process');
const { mkdtempSync, readFileSync, rmSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

// Settings from upstream that Chrome 159 for Linux does not recognize. Do not add
// new entries without checking the policy list, since these have no effect.
const KNOWN_UNKNOWN = ['FindsSettings', 'HelpMeReadSettings', 'HistorySearchSettings'];

const READ_POLICIES = `(async () => {
  const { addWebUiListener } = await import('chrome://resources/js/cr.js');
  return new Promise(resolve => {
    addWebUiListener('policies-updated', (names, values) => resolve(values));
    chrome.send('listenPoliciesUpdates');
  });
})()`;
const READ_DNS = `(async () => {
  const { sendWithPromise } = await import('chrome://resources/js/cr.js');
  return sendWithPromise('getSecureDnsSetting');
})()`;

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
    socket.onerror = () => reject(new Error('Could not connect to Chrome'));
  });
}

async function readPage(send, url, expression) {
  const { targetId } = await send('Target.createTarget', { url });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  for (let attempt = 0; attempt < 50; attempt++) {
    const { result } = await send('Runtime.evaluate',
      { expression: 'location.href + document.readyState' }, sessionId);
    if (result.value.startsWith(url) && result.value.endsWith('complete')) break;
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
  let ignored = 0;
  for (const [name, value] of Object.entries(expected)) {
    const policy = found[name];
    if (!policy) {
      errors.push(name + ': not loaded');
    } else if (policy.error) {
      if (KNOWN_UNKNOWN.includes(name)) {
        ignored++;
        console.log('No effect: ' + name + ': ' + policy.error);
      } else {
        errors.push(name + ': ' + policy.error);
      }
    } else if (!same(policy.value, value)) {
      errors.push(name + ': Chrome uses ' + JSON.stringify(policy.value));
    } else if (policy.deprecated) {
      console.log('::warning::' + name + ' is deprecated in this version of Chrome');
    }
  }
  if (dns.mode !== 'automatic') errors.push('DNS-over-HTTPS is ' + dns.mode);
  return { errors, accepted: Object.keys(expected).length - ignored };
}

async function main([binary, file]) {
  if (!file) throw new Error('Usage: node tests/chrome.cjs <chrome binary> <policy file>');
  const expected = JSON.parse(readFileSync(file, 'utf8'));
  const profile = mkdtempSync(join(tmpdir(), 'jtb-chrome-'));
  const args = ['--headless=new', '--remote-debugging-port=0', '--no-first-run', '--lang=en-US',
    '--user-data-dir=' + profile, 'about:blank'];
  if (process.getuid() === 0) args.unshift('--no-sandbox');
  const chrome = spawn(binary, args, { stdio: ['ignore', 'ignore', 'pipe'] });
  const closed = new Promise(resolve => chrome.on('close', resolve));
  try {
    const url = await Promise.race([timeout(30000, 'starting Chrome'), new Promise((resolve, reject) => {
      let log = '';
      chrome.on('error', reject);
      chrome.on('close', () => reject(new Error('Chrome stopped early:\n' + log)));
      chrome.stderr.on('data', data => {
        log += data;
        const match = log.match(/DevTools listening on (ws:\S+)/);
        if (match) resolve(match[1]);
      });
    })]);
    const { errors, accepted } = await Promise.race([timeout(30000, 'reading settings'), (async () => {
      const send = await connect(url);
      console.log((await send('Browser.getVersion')).product + ', ' + file);
      const policies = await readPage(send, 'chrome://policy/', READ_POLICIES);
      const dns = await readPage(send, 'chrome://settings/security', READ_DNS);
      return problems(expected, policies, dns);
    })()]);
    if (errors.length) throw new Error(errors.join('\n'));
    console.log('Chrome accepted ' + accepted + ' settings and DNS-over-HTTPS stays on');
  } finally {
    chrome.kill();
    await closed;
    rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
  }
}

main(process.argv.slice(2)).then(() => process.exit(0), error => {
  console.error(error.message);
  process.exit(1);
});
