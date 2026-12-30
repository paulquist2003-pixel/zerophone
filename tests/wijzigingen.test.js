'use strict';
// Wat gebeurt er als Instagram verandert? Draait filter.js in een echte Chrome (met echte opmaak,
// jsdom heeft die niet) op nagemaakte pagina's, en bootst wijzigingen van Instagram na.
// Gebruik: cd tests && npm ci && npm run test:wijzigingen   (CHROME=/pad/naar/chrome als hij elders staat)
//
// Per pagina wordt eerst echt gemeten wat er in beeld staat (.weg hoort onzichtbaar te zijn, .blijft
// zichtbaar) en daarna wat de zelfcontrole meldt. Zo valt ook op als een wijziging lekt zonder dat
// de controle het merkt. De pagina's zijn zelfbedacht: dit bewijst dat de controle deze wijzigingen
// ziet, niet dat Instagram er zo uitziet.
const fs = require('fs');
const path = require('path');
const puppeteer = require('puppeteer-core');

const RES = path.resolve(__dirname, '../Zerophone/Resources');
const FILTER_JS = fs.readFileSync(process.env.FILTER || path.join(RES, 'filter.js'), 'utf8'); // FILTER: een oudere versie ernaast leggen
const RULES = JSON.parse(fs.readFileSync(path.join(RES, 'rules.json'), 'utf8')).platforms.instagram;
const CHROME = process.env.CHROME || ['/usr/bin/google-chrome', '/usr/bin/chromium'].find(fs.existsSync);
const STEPS = [700, 700, 1100]; // in de app 6, 6 en 12 s
const PIXEL = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';

// ---------- nagemaakte pagina's ----------

const img = (style, attrs = '') => `<img src="${PIXEL}" style="${style}" ${attrs}>`;
const times = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('');

/** Eén post. `follow`: HTML van de Volgen-knop, of leeg bij een account dat je volgt. */
function post(name, { follow = '', tag = 'article', extra = '', cls = follow ? 'weg' : 'blijft', media } = {}) {
  return `<${tag} class="post"><div><a href="/${name}/">${img('width:32px;height:32px')}${name}</a>${extra}${follow}
    <button aria-label="Meer opties"><svg width="20" height="20"></svg></button></div>
    <div class="${cls}">${media || img('width:100%;height:390px;display:block')}</div>
    <div><button aria-label="Vind ik leuk"><svg></svg></button><button>Vertaling bekijken</button></div></${tag}>`;
}
const VOLGEN = '<button>Volgen</button>';
const friends = (n, o) => times(n, (i) => post('vriend' + i, o));
const strangers = (n, o) => times(n, (i) => post('vreemde' + i, { follow: VOLGEN, ...o }));
const feed = (...parts) => `<main>${parts.join('')}</main>`;

const grid = (n, href, cls, tile = img('width:100%;height:120px;display:block')) =>
  `<div style="display:grid;grid-template-columns:1fr 1fr 1fr">${times(n, (i) => `<a href="${href}${i}/"><div class="${cls}">${tile}</div></a>`)}</div>`;
const profile = (button, body) => `<main><header>${img('width:77px;height:77px')}<h2>naam</h2>${button}<button>Bericht</button></header>${body}</main>`;
const suggestedRow = `<div style="display:flex;overflow:auto">${times(5, (i) => `<div style="flex:none;width:150px"><a href="/tip${i}/">${img('width:110px;height:110px')}</a><button>Volgen</button></div>`)}</div>`;
const reels = (cls) => `<main><div id="scroll" style="height:100vh;overflow-y:scroll;scroll-snap-type:y mandatory">${times(6, () =>
  `<div style="height:100vh;scroll-snap-align:start"><video class="${cls}" style="width:100%;height:100%;display:block;background:#123"></video></div>`)}</div></main>`;

/** Door de lijst vegen, zoals een duim dat doet. */
const swipe = async (page) => {
  for (let i = 1; i < 5; i++) {
    await page.evaluate((n) => { const s = document.getElementById('scroll'); s.scrollTo(0, n * innerHeight); }, i);
    await new Promise((r) => setTimeout(r, 250));
  }
};

// ---------- scenario's ----------
// meldt: onderdelen die 'werkt niet' moeten melden. stil: onderdelen met 'niets te filteren gezien'
// (de app slaat daar pas alarm over als het eerder wel iets zag). lek: er staat iets in beeld dat weg
// hoort te zijn.

const GEWOON = [
  { name: 'feed met vrienden en voorgestelde posts', path: '/', html: feed(friends(4), strangers(2), friends(3)), ok: ['feed', 'suggested', 'language'] },
  { name: 'feed met alleen vrienden', path: '/', html: feed(friends(10)), ok: ['feed'], stil: ['suggested'] },
  { name: 'feed laadt nog', path: '/', html: '<main><div role="progressbar">...</div></main>' },
  { name: 'foutpagina', path: '/', html: '<main><h2>Er is iets misgegaan</h2><button>Opnieuw laden</button></main>' },
  { name: 'nieuw account zonder posts, met voorgestelde accounts', path: '/', html: `<main><h2>Welkom</h2>${suggestedRow}</main>` },
  { name: 'vier advertenties met Gesponsord', path: '/', html: feed(friends(4, { extra: '<button>Gesponsord</button>' }), friends(5)), ok: ['feed'], stil: ['suggested'] },
  { name: 'reels van vrienden met Origineel geluid', path: '/', html: feed(friends(9, { extra: '<button>Origineel geluid</button>' })), ok: ['feed'], stil: ['suggested'] },
  { name: 'vier posts van dezelfde vriend, naam als knop', path: '/', html: feed(times(9, () => post('anna', { extra: '<span role="button">anna</span>' }))), ok: ['feed'], stil: ['suggested'] },
  { name: 'post met meer foto\'s naast elkaar', path: '/', html: feed(friends(3, { media: `<div style="display:flex;overflow:hidden">${times(5, () => img('flex:none;width:100%;height:390px'))}</div>` })), ok: ['feed'] },
  { name: 'uitgelogd', path: '/', html: `<main><a href="/accounts/login/">Log in</a>${times(4, () => img('width:100%;height:390px;display:block'))}</main>` },
  { name: 'profiel van een vriend', path: '/anna/', html: profile('<button>Volgend</button>', grid(9, '/p/a', 'blijft')), ok: ['profile', 'language'] },
  { name: 'profiel van een vreemde', path: '/vreemde/', html: profile(VOLGEN, suggestedRow + grid(9, '/p/a', 'weg')), ok: ['profile', 'cover'] },
  { name: 'privéprofiel zonder foto\'s', path: '/prive/', html: profile(VOLGEN, '<p>Dit account is privé</p>' + suggestedRow), ok: ['profile'] },
  { name: 'profiel bestaat niet', path: '/weg/', html: '<main><h2>Deze pagina is niet beschikbaar</h2><a href="/">Terug</a></main>' },
  { name: 'opgeslagen posts', path: '/ik/saved/all-posts/', html: `<main>${grid(12, '/p/s', 'blijft')}</main>` },
  { name: 'zoeken met onzichtbaar raster', path: '/explore/', html: `<main><input>${grid(12, '/p/e', 'weg')}</main>`, ok: ['search'] },
  { name: 'losse reel', path: '/reel/AAA/', html: `<main><video class="blijft" style="width:100%;height:700px;display:block"></video></main>`, ok: ['video'] },
  { name: 'je eigen losse post', path: '/p/EIGEN/', html: `<main>${post('ik')}<button>Bekijk statistieken</button></main>` },
  { name: 'voorgestelde posts laden pas na negen posts van vrienden', path: '/', html: feed(friends(9)), ok: ['feed', 'suggested'], stil: ['suggested'],
    act: async (page) => {
      await new Promise((r) => setTimeout(r, 1800));
      await page.evaluate((h) => document.querySelector('main').insertAdjacentHTML('beforeend', h), strangers(2));
    } },
  { name: 'feedfilter uit, hoge video\'s in de feed', path: '/', html: reels('blijft'), act: swipe, rules: (r) => { delete r.feedFilter; r.textRules = []; } },
  { name: 'stories achter elkaar', path: '/stories/anna/1/', html: reels('blijft'), act: swipe },
];

const WIJZIGINGEN = [
  { name: 'Volgen heet Volg', path: '/', html: feed(friends(2), strangers(8, { follow: '<button>Volg</button>' })), lek: true, meldt: ['suggested'] },
  { name: 'Volgen heet anders en maar een deel van de posts is voorgesteld', path: '/', html: feed(friends(3), strangers(3, { follow: '<div role="button">+ Volgen</div>' }), friends(4)), lek: true, meldt: ['suggested'] },
  { name: 'Volgen is geen knop meer', path: '/', html: feed(friends(2), strangers(8, { follow: '<span>Volgen</span>' })), lek: true, stil: ['suggested'] },
  { name: 'Volgen is een pictogram zonder tekst', path: '/', html: feed(friends(2), strangers(8, { follow: '<button aria-label="Volgen"><svg></svg></button>' })), lek: true, stil: ['suggested'] },
  { name: 'posts zijn geen article meer', path: '/', html: feed(friends(3, { tag: 'div' }), strangers(5, { tag: 'div' })), lek: true, meldt: ['feed'] },
  { name: 'alleen voorgestelde posts zijn geen article meer', path: '/', html: feed(friends(3), strangers(5, { tag: 'section' })), lek: true, meldt: ['feed'] },
  { name: 'Instagram in het Duits', path: '/', lang: 'de', html: feed(friends(2), strangers(8, { follow: '<button>Folgen</button>' })), lek: true, meldt: ['language', 'suggested'] },
  { name: 'profiel in het Duits', path: '/fremder/', lang: 'de', html: profile('<button>Folgen</button>', grid(9, '/p/a', 'weg')), lek: true, meldt: ['language', 'profile'] },
  { name: 'knop op profiel heet anders', path: '/vreemde/', html: profile('<button>Abonneren</button>', grid(9, '/p/a', 'weg')), lek: true, meldt: ['profile'] },
  { name: 'links naar posts hebben een nieuw adres', path: '/vreemde/', html: profile(VOLGEN, grid(9, '/post/a', 'weg')), lek: true, meldt: ['cover'] },
  { name: 'tegels in Verkennen zijn achtergronden', path: '/explore/', html: `<main><input>${grid(12, '/x/e', 'weg', '<div style="height:120px;background-image:linear-gradient(red,blue)"></div>')}</main>`, lek: true, meldt: ['search'] },
  { name: 'Reels op een nieuw adres', path: '/clips/', html: reels('weg'), act: swipe, lek: true, meldt: ['swipe'] },
  { name: 'Reels op een nieuw adres met een code erachter', path: '/watch/AAA/', html: reels('weg'), act: swipe, lek: true, meldt: ['swipe'] },
  { name: 'een selector die de browser niet kent', path: '/', html: feed(friends(2), strangers(2)), rules: (r) => { r.feedFilter.postSelector = 'article:bestaatniet('; }, lek: true, meldt: ['script'] },
  { name: 'kapotte tekstregel: de rest van het filter blijft werken', path: '/', html: feed(`<article><span>Voorgesteld voor jou</span></article>`, friends(4), strangers(2), friends(3)), rules: (r) => { r.textRules[0].hideClosest = '((('; }, meldt: ['script'], ok: ['feed', 'suggested'] },
];

// ---------- uitvoeren ----------

async function run(browser, s) {
  const context = await browser.createBrowserContext();
  const page = await context.newPage();
  const rules = JSON.parse(JSON.stringify(RULES));
  if (s.rules) s.rules(rules);
  await page.setRequestInterception(true); // alles komt uit dit bestand; er gaat niets naar Instagram
  page.on('request', (r) => {
    if (r.url().startsWith('data:')) return r.continue();
    if (!r.isNavigationRequest()) return r.abort();
    r.respond({ contentType: 'text/html; charset=utf-8', body: `<!doctype html><html lang="${s.lang || 'nl'}"><head><script>${script}</script><style>*{box-sizing:border-box}body{margin:0}</style></head><body>${s.html}</body></html>` });
  });
  const script = `window.__msgs = []; window.webkit = { messageHandlers: { sv: { postMessage: (m) => window.__msgs.push(m) } } };
    window.__SV_CONFIG = ${JSON.stringify(rules)}; window.__SV_ENV = ${JSON.stringify({ lockZoom: true, healthSteps: STEPS })};\n${FILTER_JS}`;
  await page.goto('https://www.instagram.com' + s.path, { waitUntil: 'domcontentloaded' });
  await new Promise((r) => setTimeout(r, 400));
  if (s.act) await s.act(page);
  await new Promise((r) => setTimeout(r, STEPS.reduce((a, b) => a + b) + 500));
  const seen = await page.evaluate(() => {
    const visible = (e) => { const r = e.getBoundingClientRect(); return r.height > 0 && r.width > 0 && getComputedStyle(e).visibility === 'visible'; };
    const count = (sel) => { const all = [...document.querySelectorAll(sel)]; return [all.filter(visible).length, all.length]; };
    return { weg: count('.weg'), blijft: count('.blijft'), health: window.__msgs.filter((m) => m.type === 'health'), loaded: !!window.__SV_LOADED };
  });
  await context.close();
  return seen;
}

(async () => {
  const browser = await puppeteer.launch({ executablePath: CHROME, headless: true, args: ['--no-sandbox', '--proxy-server=http://127.0.0.1:9'], defaultViewport: { width: 390, height: 844, isMobile: true, hasTouch: true } });
  let failed = 0;
  const all = [...GEWOON.map((s) => ({ ...s, soort: 'gewoon' })), ...WIJZIGINGEN.map((s) => ({ ...s, soort: 'gewijzigd' }))]
    .filter((s) => !process.env.ONLY || s.name.includes(process.env.ONLY));
  const results = [];
  for (let i = 0; i < all.length; i += 16) results.push(...await Promise.all(all.slice(i, i + 16).map((s) => run(browser, s))));
  await browser.close();
  all.forEach((s, i) => {
    const r = results[i];
    const areas = (f) => [...new Set(r.health.filter(f).map((m) => m.area))].sort().join() || '-';
    const bad = areas((m) => !m.ok);
    const quiet = areas((m) => m.quiet);
    const good = r.health.filter((m) => m.ok && !m.quiet).map((m) => m.area);
    const problems = [];
    if (bad !== ((s.meldt || []).slice().sort().join() || '-')) problems.push(`meldt ${bad}`);
    if (quiet !== ((s.stil || []).join() || '-')) problems.push(`stil ${quiet}`);
    for (const a of s.ok || []) if (!good.includes(a)) problems.push(`${a} niet als werkend gemeld`);
    if ((r.weg[0] > 0) !== !!s.lek) problems.push(`in beeld dat weg hoort: ${r.weg[0]} van ${r.weg[1]}`);
    if (!s.act && r.blijft[0] !== r.blijft[1]) problems.push(`ten onrechte weg: ${r.blijft[1] - r.blijft[0]}`);
    if (!r.loaded) problems.push('filter.js niet helemaal uitgevoerd');
    if (problems.length) failed++;
    console.log(`  ${problems.length ? 'FAIL' : 'ok  '} [${s.soort}] ${s.name}${problems.length ? '  -> ' + problems.join('; ') + ' ' + JSON.stringify(r.health) : `: lekt ${r.weg[0] ? 'ja' : 'nee'}, meldt ${bad}${quiet === '-' ? '' : ', niets gezien: ' + quiet}`}`);
  });
  console.log(`\n${all.length - failed} geslaagd, ${failed} mislukt`);
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
