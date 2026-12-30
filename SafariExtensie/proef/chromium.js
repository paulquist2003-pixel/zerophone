'use strict';
// Draait de extensie in een echte browser (Chromium) op nagebootste pagina's van instagram.com.
// Er gaat niets naar Instagram. Dit bewijst de werking van de extensie, niet die in Safari.
// Gebruik: python3 SafariExtensie/bouw.py && NODE_PATH=$(npm root -g) node SafariExtensie/proef/chromium.js [map voor schermafdrukken]
const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const EXT = path.resolve(__dirname, '../gemaakt');
const SHOTS = process.argv[2];
let ok = 0; const bad = [];
const check = (n, c, d) => { if (c) { ok++; console.log('  ok   ' + n); } else { bad.push(n); console.log('  FAIL ' + n, d === undefined ? '' : JSON.stringify(d)); } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const css = '<meta name="viewport" content="width=device-width"><style>body{margin:0;font:16px system-ui}article{height:500px;margin:8px;padding:12px;background:#ddd;box-sizing:border-box}nav{position:fixed;bottom:0;left:0;right:0;background:#fff;padding:14px;display:flex;gap:16px}.slides{height:100vh;overflow-y:scroll}.slides video{display:block;width:100%;height:100vh;background:#334}</style>';
const nav = '<nav><a href="/">Home</a><a id="reels" href="/reels/">Reels</a><a id="explore" href="/explore/">Zoeken</a><a id="dm" href="/direct/inbox/">Berichten</a></nav>';
const post = (id, btn, t) => `<article id="${id}"><b>${t}</b> <button>${btn}</button></article>`;
const PAGES = {
  '/': '<main>' + post('a', 'Volgend', 'vriend') + post('b', 'Volgen', 'onbekende') + post('c', 'Volgend', 'vriendin') + '</main>',
  '/einde/': '',
  '/reels/': '<main><video id="reel"></video>REELS</main>',
  '/explore/search/': '<main><input id="q">ZOEKEN</main>',
  '/direct/inbox/': '<main>INBOX</main>',
  '/vreemde/': '<main><button>Volgen</button><a id="p" href="/p/X/">post</a></main>',
  '/reel/AAA/': '<main><div class="slides"><video id="v1"></video><video id="v2"></video></div></main>',
  '/reel/BBB/': '<main>volgende</main>',
};

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zp-'));
  const ctx = await chromium.launchPersistentContext(dir, {
    channel: 'chromium', headless: true, viewport: { width: 390, height: 800 }, hasTouch: true,
    args: ['--proxy-server=127.0.0.1:9', // niets verlaat de computer, ook geen voorverbinding
      `--disable-extensions-except=${EXT}`, `--load-extension=${EXT}`],
  });
  const loads = [];
  await ctx.route('**/*', (r) => {
    const u = new URL(r.request().url());
    if (u.protocol === 'chrome-extension:') return r.continue();
    if (r.request().resourceType() !== 'document') return r.fulfill({ status: 204, body: '' });
    loads.push(u.pathname);
    // Meet of er ooit iets zichtbaar was op een pagina die dicht is.
    const spy = '<script>window.gezien=0;(function f(){if(document.body&&getComputedStyle(document.documentElement).visibility==="visible")window.gezien++;requestAnimationFrame(f)})()</script>';
    r.fulfill({ contentType: 'text/html', body: `<!doctype html><html><head>${css}${spy}</head><body>${PAGES[u.pathname] || '<main>leeg</main>'}${nav}</body></html>` });
  });
  const sw = ctx.serviceWorkers()[0] || await ctx.waitForEvent('serviceworker');
  const store = (o) => sw.evaluate((x) => chrome.storage.local.set(x), o);
  const teller = async () => Object.values((await sw.evaluate(() => chrome.storage.local.get('teller'))).teller || {}).reduce((a, b) => a + b, 0);
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', (e) => errors.push(e.message));
  const go = async (p, ms = 900) => { await page.goto('https://www.instagram.com' + p, { waitUntil: 'commit' }).catch(() => {}); await sleep(ms); };
  const where = () => page.evaluate(() => location.pathname);
  const shown = (s) => page.evaluate((q) => { const e = document.querySelector(q); return !!e && getComputedStyle(e).display !== 'none' && getComputedStyle(e).visibility !== 'hidden'; }, s);
  const banner = () => page.evaluate(() => { const e = document.getElementById('zp-melding'); return e && e.textContent; });
  const shot = async (n) => { if (SHOTS) await page.screenshot({ path: path.join(SHOTS, n + '.png') }); };

  console.log('\n[feed]');
  await go('/');
  check('pagina zichtbaar na het lezen van de instellingen', await shown('#a'));
  check('voorgestelde post weg, posts van gevolgde accounts blijven', !(await shown('#b')) && await shown('#c'));
  check('knop Reels weg', !(await shown('#reels')));
  check('site ziet het filter niet', await page.evaluate(() => typeof window.__SV_CONFIG + typeof window.__ZP_RULES + typeof (window.webkit || undefined)) === 'undefinedundefinedundefined');
  await shot('feed');

  console.log('\n[Reels]');
  await go('/reels/');
  check('volledige lading van /reels/ gaat naar de feed', await where() === '/');
  check('melding na het omleiden', await banner() === 'Reels staan uit', await banner());
  check('geteld', await teller() === 1, await teller());
  await sleep(1600);
  await page.evaluate(() => { window.zelfde = 1; history.pushState({}, '', '/reels/'); document.querySelector('main').innerHTML = '<video id="reel"></video>REELS'; });
  await sleep(500);
  check('pushState van de site naar /reels/ gaat terug, zonder nieuwe lading', await where() === '/' && await page.evaluate(() => window.zelfde === 1), await where());
  check('melding', await banner() === 'Reels staan uit');
  check('weer geteld', await teller() === 2, await teller());
  await shot('reels-tegengehouden');

  console.log('\n[zoeken, profiel, losse reel]');
  await go('/explore/');
  check('/explore/ wordt het zoekscherm', await where() === '/explore/search/', await where());
  await go('/vreemde/');
  check('profiel dat je niet volgt: posts weg, uitleg erbij', !(await shown('#p')) && await shown('#sv-gate-card'));
  await go('/reel/AAA/');
  check('gedeelde reel opent', await where() === '/reel/AAA/' && await shown('#v1'));
  check('volgende video onzichtbaar en scrollen op slot', !(await shown('#v2')) && await page.evaluate(() => getComputedStyle(document.querySelector('.slides')).overflowY) === 'hidden');
  await sleep(1600);
  await page.evaluate(() => history.pushState({}, '', '/reel/BBB/'));
  await sleep(500);
  check('door naar de volgende reel gaat terug', await where() === '/reel/AAA/' && await banner() === 'Eén video bekijken mag, doorswipen niet', [await where(), await banner()]);

  console.log('\n[einde van de feed]');
  await go('/');
  await page.evaluate(() => { for (let i = 0; i < 6; i++) { const a = document.createElement('article'); a.innerHTML = '<b>tip</b> <button>Volgen</button>'; document.querySelector('main').append(a); } });
  await sleep(500);
  await page.evaluate(() => window.scrollTo(0, 99999)); await sleep(400);
  check('eindkaart na zes voorgestelde posts', await shown('#sv-feed-end'));
  await shot('einde-feed');

  console.log('\n[instellingen uit de app]');
  const rules = JSON.parse(fs.readFileSync(path.join(EXT, 'regels.js'), 'utf8').replace(/^[^{]*/, '').replace(/;\s*$/, ''));
  await store({ config: { ...rules, redirects: { ...rules.redirects, '/': '/direct/inbox/' } } });
  await go('/');
  check('Alleen berichten: de feed wordt de inbox', await where() === '/direct/inbox/');
  await store({ config: { ...rules, blockedPathPrefixes: ['/explore/'], hideSelectors: [], videoGuard: null, singleViewPathPattern: null } });
  await go('/reels/');
  check('Reels opengezet: /reels/ opent', await where() === '/reels/');

  console.log('\n[snelheid en flits]');
  await sw.evaluate(() => chrome.storage.local.remove('config'));
  loads.length = 0;
  let flash = 0;
  page.on('framenavigated', () => {});
  await page.exposeFunction('meld', (n) => { flash = Math.max(flash, n); });
  await page.addInitScript(() => { if (location.pathname === '/reels/') { const t = setInterval(() => { if (window.gezien) window.meld(window.gezien); }, 1); setTimeout(() => clearInterval(t), 3000); } });
  for (let i = 0; i < 5; i++) await go('/reels/', 500);
  check('vijf keer /reels/ geladen: geen beeld waarin de pagina zichtbaar was', flash === 0, flash);
  check('elke keer één lading van de feed erachteraan', loads.length === 10, loads);
  check('geen fouten op de pagina', errors.length === 0, errors);

  await page.goto(sw.url().replace('achtergrond.js', 'venster.html')); await sleep(300);
  check('venster toont de teller', Number(await page.textContent('#vandaag')) >= 7, await page.textContent('#vandaag'));
  await ctx.close();
  fs.rmSync(dir, { recursive: true, force: true });
  console.log(`\n${ok} geslaagd, ${bad.length} mislukt`);
  process.exit(bad.length ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
