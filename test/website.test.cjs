const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const vm = require('node:vm');
const page = readFileSync(join(__dirname, '../website/index.html'), 'utf8');
const script = page.split('<script>')[1].split('</script>')[0];

async function render(payloads, userAgent = 'Android') {
  const nodes = new Map();
  function node(id) {
    if (!nodes.has(id)) nodes.set(id, {
      dataset: {}, classList: {add() {}}, append() {}, appendChild() {},
      addEventListener() {}, setAttribute() {}, removeAttribute() {},
      querySelector: key => node(id + key),
    });
    return nodes.get(id);
  }
  await vm.runInNewContext(script, {
    navigator: { userAgent }, CSS: {supports: () => true},
    document: {
      documentElement: node('html'), getElementById: node, querySelector: node,
      createElement: node, createTextNode: node, querySelectorAll: () => [],
    },
    AbortController, setTimeout, clearTimeout,
    fetch: async () => ({ok: true, json: async () => payloads.shift()}),
  });
  return node;
}

function release(tag, name, flags = {}) {
  return { tag_name: tag, ...flags, assets: [{name, size: 1000,
    browser_download_url: 'https://github.com/Jvluoyeah/bujuan/releases/download/' + tag + '/' + name}] };
}

test('only stable assets, using the newest available version per platform', async () => {
  const node = await render([[
    release('latest', 'dev.apk'), release('v1.1.9', 'dev.apk', {prerelease:true}),
    release('v1.1.8', 'dev.apk', {draft:true}), release('v1.1.7-rc1', 'dev.apk'),
    release('v1.1.4', 'windows.zip'), release('v1.1.6', 'stable.apk'),
    release('v1.1.5', 'windows.zip'),
  ]]);
  assert.equal(node('primary-cta').href, './gh-dl/v1.1.6/stable.apk');
  assert.equal(node('.dl[data-platform="windows"][data-dl-btn]').href, './gh-dl/v1.1.5/windows.zip');
  assert.equal(node('.dl[data-platform="macos"][data-gh-link]').hidden, true);
});

test('empty proxy results fall back to the second source', async () => {
  const node = await render([[],[release('v1.1.6','macos.dmg')]],'Macintosh');
  assert.equal(node('primary-cta').href, './gh-dl/v1.1.6/macos.dmg');
});

test('no stable release never advertises a development download', async () => {
  const node = await render([[release('latest','dev.apk')],[]]);
  assert.match(node('version-badge').textContent,/暂时无法获取/);
  assert.equal(node('primary-cta').href, undefined);
});