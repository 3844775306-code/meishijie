'use strict';

// Only the fresh Edge profile created by this invocation can be retired.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

function profileForTest() {
  const repo = fs.realpathSync(path.join(__dirname, '..'));
  const cache = path.join(repo, '.cache');
  fs.mkdirSync(cache, { recursive: true });
  assert.equal(fs.realpathSync(cache), cache);
  const run = fs.mkdtempSync(path.join(cache, 'street-web-'));
  assert.match(path.basename(run), /^street-web-[A-Za-z0-9]{6}$/);
  const quarantine = path.join(cache, 'retired-' + path.basename(run));
  const preview = path.join(cache, path.basename(run) + '-preview.txt');

  function manifest(folder) {
    assert.equal(path.dirname(folder), cache);
    assert.ok(folder === run || folder === quarantine);
    assert.equal(fs.realpathSync(folder), folder);
    assert.ok(!fs.lstatSync(folder).isSymbolicLink());
    const result = [];
    function walk(dir) {
      for (const name of fs.readdirSync(dir).sort()) {
        const file = path.join(dir, name);
        const entry = fs.lstatSync(file);
        assert.ok(!entry.isSymbolicLink() && file.startsWith(folder + path.sep));
        result.push(path.relative(folder, file));
        if (entry.isDirectory()) walk(file);
      }
    }
    walk(folder);
    return result;
  }

  function dryRun() {
    const entries = manifest(run);
    assert.ok(!fs.existsSync(quarantine));
    const names = [run, ...entries.map(x => path.join(run, x))];
    fs.writeFileSync(preview, names.join('\n') + '\n', { flag: 'wx' });
    console.log('[dry-run] Only ' + run + ', ' + entries.length + ' entries. Full list ' + preview);
    return entries;
  }

  function retire() {
    const before = dryRun();
    assert.deepEqual(manifest(run), before);
    fs.renameSync(run, quarantine);
    assert.deepEqual(manifest(quarantine), before);
    fs.rmSync(quarantine, { recursive: true, force: false, maxRetries: 4, retryDelay: 250 });
    assert.ok(!fs.existsSync(run) && !fs.existsSync(quarantine));
    console.log('Isolated profile removed.');
  }
  return { run, retire };
}
module.exports = profileForTest;
