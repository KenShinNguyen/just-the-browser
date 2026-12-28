// Keep the curl/PowerShell one-liners self-contained.
const { createHash } = require('node:crypto');
const { readFileSync, writeFileSync } = require('node:fs');

const windows = [];
const unix = [];
for (const browser of ['brave', 'chrome', 'chromium', 'edge', 'firefox']) {
  windows.push(browser + '/install.reg', browser + '/uninstall.reg');
  unix.push(browser + '/' + browser + '.mobileconfig');
  if (browser !== 'edge') {
    unix.push(browser + (browser === 'firefox' ? '/policies.json' : '/managed_policies.json'));
  }
}

function digest(path) {
  return createHash('sha256').update(readFileSync(path)).digest('hex');
}

function check(script, lines) {
  const current = readFileSync(script, 'utf8');
  const block = /# BEGIN policy hashes[\s\S]*?# END policy hashes/;
  if (!block.test(current)) throw new Error('Missing checksum block in ' + script);
  const updated = current.replace(block, () =>
    ['# BEGIN policy hashes', ...lines, '# END policy hashes'].join('\n'));
  if (current === updated) return;
  if (!process.argv.includes('--write')) throw new Error('Refresh policy hashes in ' + script);
  writeFileSync(script, updated);
}

check('main.ps1', [
  '$PolicyHashes = @{',
  ...windows.map(path => "    '" + path + "' = '" + digest(path) + "'"),
  '}'
]);
check('main.sh', [
  '_expected_hash() {',
  '    case "$1" in',
  ...unix.map(path => '        ' + path + ') echo ' + digest(path) + ' ;;'),
  '        *) return 1 ;;',
  '    esac',
  '}'
]);
