// Run from the repository root. No administrator privileges or dependencies needed.
const { readFileSync } = require('node:fs');
const { retired } = require('../policies/catalog.json');

function policyNames(browser, uninstall) {
  const path = browser + (uninstall ? '/uninstall.reg' : '/install.reg');
  const lines = readFileSync(path, 'utf8').trim().split(/\r?\n/);
  if (lines.shift() !== 'Windows Registry Editor Version 5.00') {
    throw new Error(path + ': invalid registry header');
  }

  // Both files clean up the project's old Add/Remove Programs entry.
  const legacy = '[-HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JustTheBrowser' + browser + ']';
  const names = new Set();
  let key;
  for (const line of lines) {
    if (!line.trim() || line.startsWith(';')) continue;
    if (line.toLowerCase() === legacy.toLowerCase()) {
      key = undefined;
      continue;
    }
    const section = line.match(/^\[(HKEY_LOCAL_MACHINE\\SOFTWARE\\Policies\\[^\]]+)\]$/i);
    if (section) {
      key = section[1];
      continue;
    }
    const value = line.match(/^"([^"]+)"=(.+)$/);
    if (!key || !value || (value[2] === '-') !== uninstall) {
      throw new Error(path + ': unexpected operation ' + line);
    }
    const name = (key + '\\' + value[1]).toLowerCase();
    if (names.has(name)) throw new Error(path + ': duplicate ' + name);
    names.add(name);
  }
  if (!names.size) throw new Error(path + ': no policies');
  return names;
}

for (const browser of ['brave', 'chrome', 'chromium', 'edge', 'firefox']) {
  const installed = policyNames(browser, false);
  const removed = policyNames(browser, true);
  // Settings that an earlier profile installed are only removed, never installed.
  const old = new Set((retired[browser] || []).map(name => name.toLowerCase()));
  for (const name of installed) {
    if (!removed.has(name)) throw new Error('Missing removal for ' + name);
  }
  for (const name of removed) {
    if (old.delete(name.split('\\').pop())) {
      if (installed.has(name)) throw new Error('Retired setting is still installed: ' + name);
    } else if (!installed.has(name)) throw new Error('Unexpected removal of ' + name);
  }
  if (old.size) throw new Error('Missing removal for ' + [...old]);
  console.log(browser + ': matched ' + installed.size + ' policy values');
}
