const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const vm = require('node:vm');
const page = readFileSync(join(__dirname, '../website/index.html'), 'utf8');
const script = page.split('<script>')[1].split('</script>')[0];

async function render(payloads, userAgent = 'Android', extra = {}) {
  const nodes = new Map();
  function node(id) {
    if (!nodes.has(id)) nodes.set(id, {
      dataset: {}, hidden: true, children: [], attrs: {},
      replaceChildren() { this.children = []; },
      classList: {add() {}},
      append(...items) { this.children.push(...items); },
      appendChild(item) { this.children.push(item); },
      addEventListener(ev, fn) { (this._listeners ??= new Map()).set(ev, fn); },
      setAttribute(k, v) { this.attrs[k] = v; },
      removeAttribute(k) { delete this.attrs[k]; },
      querySelector: key => node(id + key),
    });
    return nodes.get(id);
  }
  const created = [];
  const win = {
    addEventListener(event, fn) { if (event === 'online') node.refresh = fn; },
  };
  await vm.runInNewContext(script, {
    window: win, matchMedia: () => ({matches:false}),
    navigator: { userAgent, platform:userAgent, maxTouchPoints:0 }, CSS: {supports: () => true},
    location: extra.location,
    localStorage: extra.localStorage,
    performance: extra.performance,
    document: {
      documentElement: node('html'), getElementById: node, querySelector: node,
      createElement: tag => {
        const el = {
          tag, children: [], dataset: {}, hidden: false, attrs: {},
          replaceChildren() { this.children = []; },
          classList: {add() {}},
          append(...items) { this.children.push(...items); },
          appendChild(item) { this.children.push(item); },
          addEventListener(ev, fn) { (this._listeners ??= new Map()).set(ev, fn); },
          setAttribute(k, v) { this.attrs[k] = v; },
          removeAttribute(k) { delete this.attrs[k]; },
          querySelector: key => {
            if (key.startsWith('.')) {
              const cls = key.slice(1);
              const found = el.children.find(c => c.className === cls);
              if (found) return found;
            }
            return node(tag + key);
          },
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
    fetch: extra.fetch || (async () => ({ok: true, json: async () => payloads.shift()})),
  });
  node.created = created;
  node.win = win;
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
    body: '<!-- force-update-from: 1.2.0 -->\n## 皮肤中心\n- 支持导入 `.zip` 与 **月相 39**，详见 [文档](https://music.mikazsuki.top)\n\n<!-- lunote-download-menu-start -->\n### Download based on your OS:\n| OS | Download |\n| Android | [![APK](https://img.shields.io/badge/APK-Universal-3DDC84)](https://example.com) |\n<!-- lunote-download-menu-end -->',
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
    lis.every(li => {
      const txt = li.children.map(c => c.textContent || '').join('');
      return !txt.includes('force-update') && !txt.includes('img.shields.io');
    }),
    'should strip HTML comment directives and GitHub download menu block from changelog',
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

test('auto speed test probes mirrors and selects the fastest verified channel', async () => {
  const rel = release('v1.3.5', 'MikazsukisPlaylist-windows-x64-Setup.exe');
  rel.assets.push(...release('v1.3.5', 'MikazsukisPlaylist-windows-x64.zip').assets);
  rel.assets.push(...release('v1.3.5', 'MikazsukisPlaylist-android.apk').assets);

  const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
  const storage = new Map();
  const node = await render([[rel]], 'Win32', {
    localStorage: {
      getItem: k => storage.get(k) ?? null,
      setItem: (k, v) => storage.set(k, v),
    },
    fetch: async (url, opts = {}) => {
      if (url === './api/releases') {
        return { ok: true, json: async () => [rel] };
      }
      if (url.startsWith('https://gh-proxy.org/')) {
        await delay(10); // fastest verified throughput
        return { ok: true, status: 206, arrayBuffer: async () => new Uint8Array(65536).buffer };
      }
      if (url.startsWith('https://gh-proxy.com/')) {
        await delay(75); // slower verified throughput
        return { ok: true, status: 206, arrayBuffer: async () => new Uint8Array(65536).buffer };
      }
      if (url.startsWith('./gh-dl/')) {
        if (opts.mode === 'no-cors') {
          await delay(5);
          return { ok: false, status: 0 };
        }
        throw new TypeError('CORS blocked');
      }
      throw new TypeError('network blocked');
    },
  });

  await node.win.__lunoteChannels.probeMirrors(true);

  assert.equal(node.win.__lunoteChannels.active, 'ghproxy');
  assert.equal(
    node('#primary').href,
    'https://gh-proxy.org/https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.5/MikazsukisPlaylist-windows-x64-Setup.exe',
  );
  assert.equal(
    node('windows.portable').href,
    'https://gh-proxy.org/https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.5/MikazsukisPlaylist-windows-x64.zip',
  );
  assert.equal(
    node('android.download').href,
    'https://gh-proxy.org/https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.5/MikazsukisPlaylist-android.apk',
  );
  assert.match(node('channel-status').textContent, /GH-Proxy · org/);

  // Manual switch overrides auto selection and persists to localStorage.
  node.win.__lunoteChannels.selectChannel('backup');
  assert.equal(storage.get('lunote_download_channel'), 'backup');
  assert.equal(
    node('#primary').href,
    'https://mikazsuki.top/music/gh-dl/v1.3.5/MikazsukisPlaylist-windows-x64-Setup.exe',
  );
  // Direct GitHub secondary link stays intact.
  assert.equal(
    node('windows.mirror').href,
    'https://github.com/Jvluoyeah/mkzmusic/releases/download/v1.3.5/MikazsukisPlaylist-windows-x64-Setup.exe',
  );
});

test('auto speed test falls back safely when all probes fail', async () => {
  const rel = release('v1.3.5', 'MikazsukisPlaylist-android.apk');
  const node = await render([[rel]], 'Android', {
    fetch: async url => {
      if (url === './api/releases') {
        return { ok: true, json: async () => [rel] };
      }
      throw new TypeError('offline');
    },
  });

  await node.win.__lunoteChannels.probeMirrors(true);
  assert.equal(node.win.__lunoteChannels.active, 'mirror');
  assert.equal(node('#primary').href, './gh-dl/v1.3.5/MikazsukisPlaylist-android.apk');
});

test('Android selects ABI APK cleanly and keeps manual selector changes across refreshes', async () => {
  function splitAndroidRelease(tag) {
    return [{
      tag_name: tag,
      assets: [
        'MikazsukisPlaylist-android.apk',
        'MikazsukisPlaylist-android_arm64-v8a.apk',
        'MikazsukisPlaylist-android_armeabi-v7a.apk',
        'MikazsukisPlaylist-android_x86_64.apk',
      ].map(name => ({ name, size: 40000000 })),
    }];
  }

  // Generic Android UA defaults to universal APK and allows switching to ARMv8/ARMv7/x86_64.
  const generic = await render([splitAndroidRelease('v1.3.10'), splitAndroidRelease('v1.3.11')], 'Linux; Android 10; K');
  assert.equal(generic('#primary').href, './gh-dl/v1.3.10/MikazsukisPlaylist-android.apk');
  const select = generic('androidselect');
  assert.equal(select.hidden, false);
  select.value = 'arm64-v8a';
  select.onchange();
  assert.equal(generic('#primary').href, './gh-dl/v1.3.10/MikazsukisPlaylist-android_arm64-v8a.apk');
  assert.equal(generic('android.download').href, './gh-dl/v1.3.10/MikazsukisPlaylist-android_arm64-v8a.apk');
  await generic.refresh();
  assert.equal(generic('#primary').href, './gh-dl/v1.3.11/MikazsukisPlaylist-android_arm64-v8a.apk');

  // Explicit x86_64 Android UA picks x86_64 automatically.
  const x64 = await render([splitAndroidRelease('v1.3.10')], 'Linux; Android 13; x86_64');
  assert.equal(x64('#primary').href, './gh-dl/v1.3.10/MikazsukisPlaylist-android_x86_64.apk');
});
