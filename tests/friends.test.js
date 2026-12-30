'use strict';
// jsdom-test voor de vriendenregel (Zerophone/Resources/friends.js, aangeroepen door filter.js).
// Nagebouwde pagina's, geen echte HTML van Instagram: bewijst de logica, niet de selectors.
// Gebruik: cd tests && npm test, of los: node friends.test.js
const fs = require('fs');
const path = require('path');
const { JSDOM, VirtualConsole } = require('jsdom');

const RES = path.resolve(__dirname, '../Zerophone/Resources');
const SOURCE = fs.readFileSync(path.join(RES, 'friends.js'), 'utf8') + '\n' + fs.readFileSync(path.join(RES, 'filter.js'), 'utf8');
const CONFIG = JSON.parse(fs.readFileSync(path.join(RES, 'rules.json'), 'utf8')).platforms.instagram;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let passed = 0;
const failures = [];
function check(name, cond, detail) {
  if (cond) { passed++; console.log('  ok   ' + name); }
  else { failures.push(name); console.log('  FAIL ' + name + (detail !== undefined ? '  -> ' + JSON.stringify(detail) : '')); }
}

function open(url, html, friends) {
  const messages = [];
  const vc = new VirtualConsole();
  let closed = false;
  vc.on('jsdomError', (e) => { if (!closed && !/Not implemented/.test(String(e.message))) check('geen fout in het script', false, e.message); });
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${html}</body></html>`, {
    url: 'https://www.instagram.com' + url, runScripts: 'outside-only', pretendToBeVisual: true, virtualConsole: vc,
  });
  const w = dom.window;
  w.innerHeight = 800;
  w.webkit = { messageHandlers: { sv: { postMessage: (m) => messages.push(JSON.parse(JSON.stringify(m))) } } };
  w.HTMLMediaElement.prototype.pause = function () { this.stopped = true; };
  w.__SV_CONFIG = JSON.parse(JSON.stringify(CONFIG));
  w.__SV_ENV = {};
  w.__SV_FRIENDS = friends;
  w.eval(SOURCE);
  return {
    w, d: w.document, messages,
    byType: (t) => messages.filter((m) => m.type === t),
    hidden: (id) => w.getComputedStyle(w.document.getElementById(id)).display === 'none',
    card: () => w.document.getElementById('sv-friend-card'),
    go(p, html2) { w.history.pushState({}, '', p); if (html2 !== undefined) w.document.body.innerHTML = html2; w.__SV_route(); },
    close() { closed = true; w.close(); },
  };
}

const post = (id, name, extra = '') => `<article id="${id}"><header><a href="/${name}/"><img></a><a href="/${name}/">${name}</a>${extra}</header><p>tekst <a href="/anders/">@anders</a></p></article>`;
const ON = (names, more) => Object.assign({ on: true, self: 'ik', names, pending: {}, sync: false }, more);

async function testFeed() {
  console.log('\n[feed]');
  const html = '<main>' + post('a', 'alice') + post('b', 'winkel') + post('c', 'vreemd', '<button>Volgen</button>') + post('d', 'ik') +
    '<article id="e"><p>geen maker</p></article>' + post('f', 'Constructor') + '</main>';
  const e = open('/', html, ON(['alice']));
  await sleep(200);
  check('post van een vriend blijft', !e.hidden('a'));
  check('post van een gevolgd account dat geen vriend is, verdwijnt', e.hidden('b'));
  check('voorgestelde post verdwijnt', e.hidden('c'));
  check('eigen post blijft', !e.hidden('d'));
  check('post zonder herkenbare maker blijft en telt mee', !e.hidden('e') && e.w.__SV_state().friends.unknownPosts === 1, e.w.__SV_state().friends);
  check('een vreemde accountnaam (constructor) is geen vriend', e.hidden('f'));
  e.d.querySelector('main').insertAdjacentHTML('beforeend', post('g', 'bedrijf') + post('h', 'ALICE'));
  await sleep(300);
  check('later geladen posts ook, hoofdletters maken niet uit', e.hidden('g') && !e.hidden('h'));
  e.w.__SV_setFriends(ON(['alice', 'winkel', 'vreemd']));
  check('nieuwe vriend verschijnt zonder herladen', !e.hidden('b') && e.hidden('g'));
  check('voorgestelde post blijft weg', e.hidden('c'));
  e.w.__SV_setFriends(ON(['winkel']));
  check('verwijderde vriend verdwijnt meteen', e.hidden('a') && !e.hidden('b'));
  e.d.querySelectorAll('#b a').forEach((a) => a.setAttribute('href', '/bedrijf/'));
  await sleep(300);
  check('hergebruikte post met een andere maker wordt opnieuw beoordeeld', e.hidden('b'));
  e.close();

  const off = open('/', html, { on: false, self: 'ik', names: ['alice'], pending: {}, sync: false });
  const none = open('/', html, undefined);
  await sleep(200);
  check('regel uit: gevolgd account blijft, voorgesteld niet', !off.hidden('b') && off.hidden('c'));
  check('zonder gegevens uit de app gelijk aan uit', !none.hidden('b') && none.hidden('c'));
  off.close(); none.close();
}

async function testFeedEnd() {
  console.log('\n[einde van de feed]');
  const many = (n, name, from = 0) => Array.from({ length: n }, (_, i) => post('x' + (i + from), name + (i + from))).join('');
  const e = open('/', '<main>' + post('a', 'alice') + many(14, 'winkel') + '</main>', ON(['alice']));
  await sleep(200);
  check('veertien andere posts op rij: feed gaat door', !e.w.__SV_state().feedFilter.ended);
  e.d.querySelector('main').insertAdjacentHTML('beforeend', many(1, 'winkel', 14));
  await sleep(300);
  check('vijftien op rij: feed stopt', e.w.__SV_state().feedFilter.ended && e.byType('feedEnd').length === 1);
  check('de kaart zegt eerlijk waarom', /vijftien posts op rij/.test(e.d.getElementById('sv-feed-end').textContent), e.d.getElementById('sv-feed-end').textContent);
  e.w.__SV_setFriends(ON(['alice', 'winkel14']));
  check('is de laatste nu een vriend, dan is het einde weg', !e.w.__SV_state().feedFilter.ended && !e.hidden('x14'));
  e.close();
  const s = open('/', '<main>' + post('a', 'alice') + Array.from({ length: 5 }, (_, i) => post('s' + i, 'tip' + i, '<button>Volgen</button>')).join('') + '</main>', ON(['alice']));
  await sleep(200);
  check('vijf voorgestelde posts: je bent bij', s.w.__SV_state().feedFilter.ended && /Je bent bij/.test(s.d.getElementById('sv-feed-end').textContent));
  s.close();
}

async function testProfile() {
  console.log('\n[profielen en losse posts]');
  const prof = (btn) => `<main><button>${btn}</button><a id="p" href="/p/X/">post</a></main>`;
  const e = open('/winkel/', prof('Volgend'), ON(['alice']));
  await sleep(200);
  check('gevolgd maar geen vriend: posts dicht, met kaart', e.hidden('p') && /winkel staat niet op je vriendenlijst/.test(e.card().textContent));
  const b = e.card().querySelector('button');
  b.dispatchEvent(new e.w.MouseEvent('click', { bubbles: true }));
  check('nagemaakte klik telt niet als keuze', e.byType('friendRequest').length === 0);
  e.w.__SV_setFriends(ON(['alice'], { pending: { winkel: 'vr 1 jan. 10:12' } }));
  check('in de wacht: tijd op de kaart, geen knop, nog dicht', /Vanaf vr 1 jan\. 10:12/.test(e.card().textContent) && !e.card().querySelector('button') && e.hidden('p'));
  e.w.__SV_setFriends(ON(['alice', 'winkel']));
  check('bedenktijd om: open, kaart weg', !e.hidden('p') && !e.card());
  e.go('/alice/', prof('Volgen'));
  check('vriend die je niet volgt is open', !e.hidden('p') && !e.card());
  e.go('/ik/', prof('Deel'));
  check('eigen profiel is open', !e.hidden('p'));
  e.go('/p/Q/', '<main><header><a href="/winkel2/">winkel2</a></header><a id="p" href="/winkel2/p/ander/">meer</a><a id="q" href="/p/Q/">zelf</a></main>');
  await sleep(200);
  check('losse post van een ander: de post zelf wel, meer posts niet, geen kaart', e.hidden('p') && !e.hidden('q') && !e.card());
  e.go('/winkel2/reposts/', '<main><a id="p" href="/p/X/">post</a></main>');
  check('ook het tabblad met gedeelde posts is dicht', e.hidden('p'));
  e.go('/direct/inbox/', '<main><a id="p" href="/p/X/">post</a></main>');
  check('berichten zijn vrij', !e.hidden('p') && !e.card());
  e.close();
}

async function testStories() {
  console.log('\n[stories]');
  const tray = '<main><ul><li id="s1"><button aria-label="Story by alice, not seen"></button></li><li id="s2"><button aria-label="Story by winkel, not seen"></button></li></ul><a id="s3" href="/stories/winkel/1/">x</a></main>';
  const e = open('/', tray, ON(['alice']));
  await sleep(200);
  check('storybalk: alleen vrienden', !e.hidden('s1') && e.hidden('s2') && e.hidden('s3'));
  const cover = () => e.w.getComputedStyle(e.d.body).visibility === 'hidden';
  e.go('/stories/alice/1/', '<section><video id="v"></video></section>');
  check('story van een vriend speelt', !cover() && !e.byType('friendStory').length);
  e.go('/stories/winkel/2/');
  check('doorloop naar een ander: afgedekt, stil en gemeld', cover() && e.d.getElementById('v').stopped && e.byType('friendStory').length === 1);
  await sleep(200);
  check('één melding', e.byType('friendStory').length === 1);
  e.go('/');
  check('daarna weer zichtbaar', !cover());
  e.go('/stories/highlights/123/');
  check('highlights en eigen story mogen', !cover());
  e.go('/stories/ik/3/');
  check('eigen story mag', !cover());
  e.close();
}

async function testReading() {
  console.log('\n[meelezen]');
  const row = (n, btn) => `<div><div><a href="/${n}/"><img></a></div><div><a href="/${n}/">${n}</a></div><button>${btn}</button></div>`;
  const sync = { on: false, self: 'ik', names: [], pending: {}, sync: true };
  const e = open('/ik/following/', `<nav><a href="/explore/">x</a><a href="/ik/">ik</a></nav><main><div id="l">${row('alice', 'Volgend')}${row('winkel', 'Volgend')}</div></main>`, sync);
  await sleep(700);
  const seen = (env, l) => env.byType('friendSeen').filter((m) => m.list === l).flatMap((m) => m.names).sort().join();
  check('namen uit Volgend, zonder jezelf en menu', seen(e, 'following') === 'alice,winkel', e.messages);
  e.d.getElementById('l').insertAdjacentHTML('beforeend', row('bob', 'Volgend') + row('tip', 'Volgen'));
  await sleep(700);
  check('verder scrollen leest nieuwe rijen, suggestie niet', seen(e, 'following') === 'alice,bob,winkel', seen(e, 'following'));
  e.go('/ik/followers/', `<main><a href="/ik/">ik</a><a href="/achtergrond/">x</a></main><div role="dialog"><div>${row('alice', 'Verwijderen')}${row('fan', 'Verwijderen')}</div></div>`);
  await sleep(700);
  check('Volgers in een venster: alleen het venster', seen(e, 'followers') === 'alice,fan', seen(e, 'followers'));
  e.go('/alice/followers/', `<main><div>${row('iemand', 'Volgen')}</div></main>`);
  await sleep(700);
  check('lijst van iemand anders wordt nooit gelezen', !/iemand/.test(JSON.stringify(e.messages)));
  e.close();

  const st = open('/ik/following/', `<main><div id="l">${row('alice', 'Volgend')}${row('winkel', 'Volgend')}</div></main>`, sync);
  await sleep(700);
  st.d.getElementById('l').insertAdjacentHTML('beforeend', row('laat', 'Volgend')); // nog niet gelezen bij de wissel
  st.go('/ik/followers/');
  await sleep(700);
  check('oude lijst die blijft staan, telt niet als Volgers', seen(st, 'followers') === '', seen(st, 'followers'));
  st.d.getElementById('l').innerHTML = row('alice', 'Verwijderen') + row('fan', 'Verwijderen');
  await sleep(700);
  check('de nieuwe lijst wel', seen(st, 'followers') === 'alice,fan', seen(st, 'followers'));
  st.close();

  const quiet = open('/ik/following/', `<main>${row('alice', 'Volgend')}</main>`, ON([]));
  await sleep(700);
  check('niet gevraagd: niets lezen', !quiet.byType('friendSeen').length);
  quiet.close();
  const own = '<main><h2>ik</h2><a href="/accounts/edit/">Profiel bewerken</a><a href="/winkel/">winkel</a></main>';
  const moved = open('/ik/', own, ON(['alice']));
  await sleep(200);
  moved.go('/winkel/');
  moved.d.body.appendChild(moved.d.createElement('div'));
  await sleep(300);
  check('oud profiel onder een nieuw adres: niet jezelf', !moved.byType('friendSelf').length, moved.messages);
  moved.close();
  const self = open('/ik/', '<main><h2>ik</h2><a href="/accounts/edit/">Profiel bewerken</a></main>', { on: false, self: null, names: [], pending: {}, sync: true });
  await sleep(200);
  check('eigen profiel wordt herkend', self.byType('friendSelf').length === 1 && self.byType('friendSelf')[0].name === 'ik', self.messages);
  self.close();
}

function testRules() {
  console.log('\n[rules.json]');
  const r = CONFIG.friendRule;
  check('sleutels gelijk aan de Swift-struct', Object.keys(r).sort().join() === 'doneText,endAfterHidden,endText,reservedNames,storyItemSelector,storyLabelPatterns');
  const exempt = CONFIG.followGate.exemptPathPrefixes.map((p) => p.replace(/\//g, ''));
  check('elk vrijgesteld pad is ook een gereserveerde naam', exempt.every((n) => r.reservedNames.includes(n)), exempt.filter((n) => !r.reservedNames.includes(n)));
  check('getal in endText klopt met endAfterHidden', r.endAfterHidden === 15 && /vijftien/.test(r.endText));
}

(async () => {
  testRules();
  for (const t of [testFeed, testFeedEnd, testProfile, testStories, testReading]) await t();
  console.log(`\n${passed} geslaagd, ${failures.length} mislukt`);
  if (failures.length) { console.log('Mislukt:\n - ' + failures.join('\n - ')); process.exit(1); }
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(2); });
