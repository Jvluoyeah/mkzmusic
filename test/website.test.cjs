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
      dataset: {}, hidden: true, replaceChildren() {}, classList: {add() {}}, append() {}, appendChild() {},
      addEventListener() {}, setAttribute() {}, removeAttribute() {},
      querySelector: key => node(id + key),
    });
    return nodes.get(id);
  }
  const created = [];
  await vm.runInNewContext(script, {
    window: {addEventListener(event,fn){if(event==='online')node.refresh=fn}}, matchMedia: () => ({matches:false}),
    navigator: { userAgent, platform:userAgent, maxTouchPoints:0 }, CSS: {supports: () => true},
    document: {
      documentElement: node('html'), getElementById: node, querySelector: node,
      createElement: tag => {
        const el = {
          tag, children: [], dataset: {}, hidden: false,
          replaceChildren() { this.children = []; },
          classList: {add() {}},
          append(...items) { this.children.push(...items); },
          appendChild(item) { this.children.push(item); },
          addEventListener() {}, setAttribute() {}, removeAttribute() {},
          querySelector: key => node(tag + key),
        };
        created.push(el);
        return el;
      },
      createTextNode: text => ({ tag: '#text', textContent: text }),
      querySelectorAll: selector => selector === '[data-platform]'
        ? ['windows','macos','android','linux'].map(platform => {
            const row = node(platform);
            row.dataset.platform = platform;
            return row;
          }) : [],
    },
    AbortController, setTimeout, clearTimeout,
    fetch: async () => ({ok: true, json: async () => payloads.shift()}),
  });
  node.created = created;
  return node;
}

function release(tag, name, flags = {}) {
  return { tag_name: tag, ...flags, assets: [{name, size: 1000,
    browser_download_url: 'https://github.com/Jvluoyeah/mkzmusic/releases/download/' + tag + '/' + name}] };
}

test('only stable assets, using the newest available version per platform', async () => {
  const node = await render([[
    release('latest', 'dev-android.apk'), release('v1.1.9', 'dev-android.apk', {prerelease:true}),
    release('v1.1.8', 'dev-android.apk', {draft:true}), release('v1.1.7-rc1', 'dev-android.apk'),
    release('v1.1.4', 'windows.zip'), release('v1.1.6', 'stable-android.apk'),
    release('v1.1.5', 'windows.zip'),
  ]]);
  assert.equal(node('#primary').href, './gh-dl/v1.1.6/stable-android.apk');
  assert.equal(node('windows.download').href, './gh-dl/v1.1.5/windows.zip');
  assert.equal(node('macos.mirror').hidden, true);
});

test('empty proxy results fall back to the second source', async () => {
  const node = await render([[],[release('v1.1.6','macos.dmg')]],'Macintosh');
  assert.equal(node('#primary').href, './gh-dl/v1.1.6/macos.dmg');
});

test('no stable release never advertises a development download', async () => {
  const node = await render([[release('latest','dev-android.apk')],[]]);
  assert.match(node('#changes p').textContent,/暂时无法读取/);
  assert.equal(node('#primary').href, undefined);
});
test('Windows defaults to setup and offers a separate portable build', async () => {
  const stable = release('v1.1.8', 'player-windows-x64.zip');
  stable.assets.push(...release('v1.1.8', 'player-windows-x64-Setup.exe').assets);
  const node = await render([[stable]], 'Win32');
  assert.equal(node('#primary').href, './gh-dl/v1.1.8/player-windows-x64-Setup.exe');
  assert.equal(node('windows.portable').href, './gh-dl/v1.1.8/player-windows-x64.zip');
  assert.equal(node('windows.portable').hidden, false);
});
test('Linux chooses the native package when identifiable and keeps manual changes', async () => {
  function packages(tag) {
    return [{tag_name:tag, assets:['amd64.deb','x86_64.rpm','x86_64.AppImage']
      .map(suffix=>({name:'player-linux-'+suffix,size:2000}))}];
  }
  for (const [ua, suffix] of [['Ubuntu','amd64.deb'],['Fedora','x86_64.rpm'],['','x86_64.AppImage']]) {
    const node = await render([packages('v1.1.31'),packages('v1.1.32')], 'X11; '+ua+'; Linux x86_64');
    assert.equal(node('#primary').href, './gh-dl/v1.1.31/player-linux-'+suffix);
    const select = node('linuxselect');
    select.value='rpm';
    select.onchange();
    assert.equal(node('linux.download').href, './gh-dl/v1.1.31/player-linux-x86_64.rpm');
    assert.match(node('linux.mirror').href, /github.com.*x86_64\.rpm$/);
    await node.refresh();
    assert.equal(node('#primary').href, './gh-dl/v1.1.32/player-linux-x86_64.rpm');
  }
  for(const ua of ['Linux aarch64','Linux x86_64 Android','CrOS Linux x86_64']){
    const node=await render([packages('v1.1.31')],ua);
    assert.equal(node('#primary').href, undefined);
  }
});

test('Linux matches new linux-amd64.deb and falls back to legacy kubuntu deb', async () => {
  const modern = await render([[release('v1.1.16', 'MikazsukisPlaylist-linux-amd64.deb')]], 'Linux x86_64');
  assert.equal(modern('#primary').href, './gh-dl/v1.1.16/MikazsukisPlaylist-linux-amd64.deb');
  assert.equal(modern('linux.download').href, './gh-dl/v1.1.16/MikazsukisPlaylist-linux-amd64.deb');

  const legacy = await render([[release('v1.1.15', 'MikazsukisPlaylist-kubuntu-24.04-amd64.deb')]], 'Linux x86_64');
  assert.equal(legacy('#primary').href, './gh-dl/v1.1.15/MikazsukisPlaylist-kubuntu-24.04-amd64.deb');
  assert.equal(legacy('linux.download').href, './gh-dl/v1.1.15/MikazsukisPlaylist-kubuntu-24.04-amd64.deb');
});

test('changelog renders Markdown headings, inline code, bold, and links safely', async () => {
  const rel = release('v1.1.16', 'MikazsukisPlaylist-windows-x64-Setup.exe', {
    body: '<!-- force-update-from: 1.2.0 -->\n## 皮肤中心\n- 支持导入 `.zip` 与 **月相 39**，详见 [文档](https://music.mikazsuki.top)',
  });
  const node = await render([[rel]], 'Win32');
  const h4 = node.created.find(el => el.tag === 'h4');
  const code = node.created.find(el => el.tag === 'code');
  const strong = node.created.find(el => el.tag === 'strong');
  const link = node.created.find(el => el.tag === 'a');
  const lis = node.created.filter(el => el.tag === 'li');
  assert.ok(h4, 'should render ## heading as h4');
  assert.equal(code?.textContent, '.zip');
  assert.equal(strong?.textContent, '月相 39');
  assert.equal(link?.href, 'https://music.mikazsuki.top');
  assert.ok(
    lis.every(li => !li.children.map(c => c.textContent || '').join('').includes('force-update')),
    'should strip HTML comment directives from changelog',
  );
});

test('refresh skips unfinished uploads and retains stable downloads offline', async () => {
  const pending=release('v2.0.0','next-android.apk');
  pending.assets[0].state='new';
  const preview=release('latest','preview-android.apk',{prerelease:true});
  const node=await render([[pending,preview,release('v1.9.0','first-android.apk')],
    [release('v2.0.0','next-android.apk')],[],[]]);
  assert.equal(node('#preview').href,'https://github.com/Jvluoyeah/mkzmusic/releases/tag/latest');
  assert.equal(node('#primary').href,'./gh-dl/v1.9.0/first-android.apk');
  await node.refresh();
  assert.equal(node('#primary').href,'./gh-dl/v2.0.0/next-android.apk');
  await node.refresh();
  assert.equal(node('#version').textContent,'正式版  /  v2.0.0');
  assert.equal(node('#primary').href,'./gh-dl/v2.0.0/next-android.apk');
});
