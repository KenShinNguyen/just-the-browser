// Ask a real Floorp (or Firefox) which policies are active, over its Marionette port.
// Usage: node tests/floorp.cjs <browser> <policies.json | none>
const assert = require('node:assert');
const { spawn } = require('node:child_process');
const { mkdtempSync, readFileSync } = require('node:fs');
const net = require('node:net');
const { tmpdir } = require('node:os');
const { join } = require('node:path');

const [browser, file] = process.argv.slice(2);
const expected = file === 'none' ? {} : JSON.parse(readFileSync(file, 'utf8')).policies;
const profile = mkdtempSync(join(tmpdir(), 'jtb-'));
const child = spawn(browser, ['-headless', '-no-remote', '-marionette', '-profile', profile],
  { stdio: 'ignore', env: { ...process.env, MOZ_REMOTE_ALLOW_SYSTEM_ACCESS: '1' } });
child.on('error', fail);
setTimeout(() => fail(new Error('The browser did not answer in time')), 90000).unref();

function fail(error) {
  console.error(error.message);
  child.kill();
  process.exit(1);
}

const pause = () => new Promise((resolve) => setTimeout(resolve, 500));

async function connect() {
  const socket = net.connect(2828, '127.0.0.1');
  const open = await new Promise((resolve) => {
    socket.once('connect', () => resolve(true));
    socket.once('error', () => resolve(false));
  });
  return open ? socket : null;
}

async function main() {
  let socket;
  while (!(socket = await connect())) await pause();
  const waiting = [];
  let buffer = Buffer.alloc(0);
  socket.on('error', () => {});
  socket.on('data', (data) => {
    // Each message is "<length in bytes>:<json>".
    buffer = Buffer.concat([buffer, data]);
    while (buffer.includes(':')) {
      const start = buffer.indexOf(':') + 1;
      const end = start + Number(buffer.subarray(0, start - 1));
      if (buffer.length < end) return;
      const message = JSON.parse(buffer.subarray(start, end));
      buffer = buffer.subarray(end);
      waiting.shift()?.(message);
    }
  });
  let id = 0;
  const greeting = new Promise((resolve) => waiting.push(resolve));
  await greeting;
  const send = async (command, parameters = {}) => {
    const text = JSON.stringify([0, ++id, command, parameters]);
    const reply = new Promise((resolve) => waiting.push(resolve));
    socket.write(Buffer.byteLength(text) + ':' + text);
    const [, , error, result] = await reply;
    if (error) throw new Error(command + ': ' + error.message);
    return result;
  };
  await send('WebDriver:NewSession');
  await send('Marionette:SetContext', { value: 'chrome' });
  const { value } = await send('WebDriver:ExecuteScript', {
    script: `return [Services.appinfo.name, Services.appinfo.version,
      JSON.stringify(Services.policies.getActivePolicies() || {})];`,
    args: [],
  });
  const [name, version, active] = value;
  assert.deepStrictEqual(JSON.parse(active), expected);
  console.log(`${name} ${version}: ${Object.keys(expected).length} active policies, as expected`);
  await send('Marionette:Quit', { flags: ['eForceQuit'] });
  // Wait for the port to close, so the next check cannot reach this browser.
  for (let old; (old = await connect()); await pause()) old.destroy();
  process.exit(0);
}

main().catch(fail);
