// Zerophone filterlaag. Wordt bij documentStart in elke pagina geïnjecteerd,
// direct na `window.__SV_CONFIG = {...}` (de regels van het platform) en
// `window.__SV_ENV = {...}` (instellingen uit de app).
//
// Onderdelen:
//  1. CSS: verbergt navigatie-items en haalt "browsergevoel" weg
//  2. Tekstregels: verbergt bijv. "Voorgesteld voor jou"-posts (alleen nieuwe DOM-knopen)
//  3. Volgpoort: op profielen/posts van accounts die je niet volgt geen content
//     3b. Zoeken zonder herladen: Verkennen opent in de site zelf, met een onzichtbaar raster
//  4. Videobewaking: in een reelviewer mag één video, doorswipen niet
//     4b. Afscherming: scrollslot en maskeren, zodat de volgende video niet eens in beeld komt
//  5. Routes en klikken op geblokkeerde links doorgeven aan Swift
//  6. Klaar-signaal: Swift houdt het eigen laadscherm vast tot de site echt iets toont
//  7. Zelfcontrole: doet het filter nog wat het moet doen, ook als Instagram verandert?
//
// Draait in een eigen, afgeschermde JavaScript-wereld (WKContentWorld "zerophone"): dezelfde
// DOM, maar de scripts van de site zien de variabelen hieronder niet en kunnen geen berichten
// aan Swift sturen. Gevolg: pushState van de site is hier niet te onderscheppen; Swift ziet de
// wissel aan webView.url en roept dan `__SV_route()` aan.
(function () {
  'use strict';
  var cfg = window.__SV_CONFIG;
  var env = window.__SV_ENV || {};
  if (!cfg || window.__SV_ACTIVE) return;
  // Een echte tik van de gebruiker. Swift opent Safari of Mail alleen kort na een tik, zodat een
  // pagina dat niet uit zichzelf kan. Staat boven de hostcontrole: ook bij inloggen nodig.
  document.addEventListener('click', function (e) {
    if (e.isTrusted) post({ type: 'tap' });
  }, true);
  // Tussenpagina's en hulppagina's van het platform zijn niet de site zelf: l.instagram.com/ is
  // geen feed, en een controle daar zou onterecht "niet herkend" melden.
  if ((env.otherHosts || []).indexOf((location.hostname || '').toLowerCase()) >= 0) return;
  // Op een host die alleen voor bepaalde paden mag (inloggen via facebook.com) doet het filter
  // niets: de regels zijn voor de site zelf geschreven. Swift bewaakt daar de paden.
  if (cfg.hostPathAllow) {
    var hn = (location.hostname || '').toLowerCase();
    for (var hs in cfg.hostPathAllow) {
      if (hn === hs || hn.slice(-(hs.length + 1)) === '.' + hs) return;
    }
  }
  window.__SV_ACTIVE = true;

  var THROTTLE_MS = 150;       // hooguit zo vaak nieuwe DOM verwerken
  var MAX_QUEUE = 300;         // daarboven één volledige ronde i.p.v. losse knopen
  var GATE_PENDING_MS = 2500;  // zo lang content verbergen zolang de volgstatus onbekend is
  var RECENT_MS = 400;         // "net nog in beeld" voor de videobewaking
  var POST_THROTTLE_MS = 1500;
  var LOCK_MIN_OVERLAY = 0.85; // in DM's alleen een (bijna) schermvullende viewer op slot zetten
  var MAX_DEPTH = 12;          // zo ver omhoog zoeken naar slides rond de geopende video
  var MIN_MOVE_PX = 4;         // kleinere vingerbewegingen zijn nog geen veeg

  // ---------- hulpfuncties ----------

  function post(msg) {
    try { window.webkit.messageHandlers.sv.postMessage(msg); } catch (e) {}
  }

  function norm(path) {
    var p = (path || '/').toLowerCase();
    return p.charAt(p.length - 1) === '/' ? p : p + '/';
  }

  function startsWithAny(p, list) {
    if (!list) return false;
    for (var i = 0; i < list.length; i++) if (p.indexOf(list[i]) === 0) return true;
    return false;
  }

  function regexes(list) {
    return (list || []).map(function (s) { return new RegExp(s); });
  }

  function matchesAny(p, res) {
    for (var i = 0; i < res.length; i++) if (res[i].test(p)) return true;
    return false;
  }

  function toSet(list) {
    var s = {};
    (list || []).forEach(function (t) { s[t] = true; });
    return s;
  }

  // Zelfde volgorde als PlatformRules in Swift: redirect, uitzondering, blokkade.
  function classify(path) {
    var p = norm(path);
    if (cfg.redirects && cfg.redirects[p]) return { action: 'redirect', to: cfg.redirects[p] };
    if (startsWithAny(p, cfg.allowedPathPrefixes)) return { action: 'allow' };
    if (cfg.blockedExactPaths.indexOf(p) !== -1) return { action: 'block' };
    if (startsWithAny(p, cfg.blockedPathPrefixes)) return { action: 'block' };
    return { action: 'allow' };
  }
  window.__SV_classify = classify; // handig bij debuggen via Web Inspector

  // Elk onderdeel apart uitvoeren: gaat er één stuk (bijv. een selector die WebKit niet kent), dan
  // blijven de andere werken en meldt de zelfcontrole het. `name` is een vast woord.
  var stepErrors = {};
  function guarded(name, fn, arg) {
    try { fn(arg); } catch (e) {
      if (stepErrors[name]) return;
      stepErrors[name] = true;
      post({ type: 'health', area: 'script', ok: false });
    }
  }

  // ---------- 1. CSS ----------

  var baseCss = [
    // Geen grijze flits bij tikken en geen iOS-menu of selectie bij lang drukken op links/knoppen.
    '*{-webkit-tap-highlight-color:transparent!important}',
    'a,img,video,button,[role="button"]{-webkit-touch-callout:none!important}',
    'a,img,button,[role="button"]{-webkit-user-select:none!important;user-select:none!important}',
    // Eindkaart van de feed (zie 2c).
    '#sv-feed-end{position:fixed;left:16px;right:16px;z-index:2147483000;display:none;padding:18px 16px;border-radius:16px;' +
      'text-align:center;font:600 16px/1.35 -apple-system,system-ui,sans-serif;font:-apple-system-headline;line-height:1.35;pointer-events:none;background:#efefef;color:#111}',
    '@media (prefers-color-scheme:dark){#sv-feed-end{background:#262626;color:#f5f5f5}}',
    // Uitleg op een afgeschermd profiel (zie 3). Boven de onderbalk van de site.
    '#sv-gate-card{position:fixed;left:16px;right:16px;bottom:calc(72px + env(safe-area-inset-bottom));z-index:2147483000;' +
      'padding:14px 16px;border-radius:16px;text-align:center;font:500 15px/1.35 -apple-system,system-ui,sans-serif;font:-apple-system-subheadline;line-height:1.35;' +
      'pointer-events:none;background:#efefef;color:#111}',
    '@media (prefers-color-scheme:dark){#sv-gate-card{background:#262626;color:#f5f5f5}}',
    // De letters volgen de tekstgrootte van iOS (-apple-system-...), tot de kaart niet meer past.
    '#sv-feed-end span,#sv-gate-card span{font-size:min(1em,28px)}'
  ];
  var staticCss = baseCss.concat(cfg.hideSelectors.map(function (s) {
    return s + '{display:none!important}';
  })).join('\n');

  function styleEl(id) {
    var el = document.getElementById(id);
    if (!el) {
      el = document.createElement('style');
      el.id = id;
      (document.head || document.documentElement).appendChild(el);
    }
    return el;
  }

  function ensureStyle() {
    var el = styleEl('sv-style');
    if (el.textContent !== staticCss) el.textContent = staticCss;
  }

  // Geen pinch-zoom en geen automatisch inzoomen als je een DM typt.
  function lockZoom() {
    if (!env.lockZoom || !document.head) return;
    var meta = document.querySelector('meta[name="viewport"]');
    if (!meta) {
      meta = document.createElement('meta');
      meta.setAttribute('name', 'viewport');
      document.head.appendChild(meta);
    }
    var current = meta.getAttribute('content') || '';
    var parts = {};
    var order = [];
    current.split(',').forEach(function (kv) {
      var i = kv.indexOf('=');
      if (i < 0) return;
      var k = kv.slice(0, i).trim().toLowerCase();
      if (!(k in parts)) order.push(k);
      parts[k] = kv.slice(i + 1).trim();
    });
    function set(k, v, onlyIfMissing) {
      if (onlyIfMissing && k in parts) return;
      if (!(k in parts)) order.push(k);
      parts[k] = v;
    }
    set('width', 'device-width', true);
    set('initial-scale', '1', true);
    set('maximum-scale', '1');
    set('user-scalable', 'no');
    var content = order.map(function (k) { return k + '=' + parts[k]; }).join(', ');
    if (content !== current) meta.setAttribute('content', content);
  }

  // ---------- 2. Tekstregels ----------

  var textIndex = {};
  cfg.textRules.forEach(function (rule) {
    rule.texts.forEach(function (t) {
      (textIndex[t] = textIndex[t] || []).push(rule.hideClosest);
    });
  });
  var hasTextRules = cfg.textRules.length > 0;

  function hideEl(el) {
    if (el && !el.hasAttribute('data-sv-hidden')) {
      el.setAttribute('data-sv-hidden', '1');
      el.style.setProperty('display', 'none', 'important');
    }
  }

  function checkText(node) {
    var value = node.nodeValue;
    if (!value || value.length > 80) return;
    var closest = textIndex[value.trim()];
    if (!closest || !node.parentElement) return;
    for (var i = 0; i < closest.length; i++) hideEl(node.parentElement.closest(closest[i]));
  }

  function applyTextRulesIn(root) {
    if (!hasTextRules || !root) return;
    if (root.nodeType === 3) { checkText(root); return; }
    if (root.nodeType !== 1) return;
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    var node;
    while ((node = walker.nextNode())) checkText(node);
  }

  // ---------- 2b. Feedfilter ----------
  // Op de hoofdfeed: verberg elke post met een Volgen-knop. Die post komt van een account
  // dat je niet volgt ("Aanbevolen voor jou" en dergelijke), ook als er geen label boven staat.

  var ff = cfg.feedFilter || null;
  var ffTexts = ff ? toSet(ff.followTexts) : {};
  var ffHidden = 0;
  var ffUnmatched = 0;

  function onFeed() {
    return !!ff && ff.feedPaths.indexOf(norm(location.pathname)) !== -1;
  }

  function checkFeedButton(btn) {
    var t = (btn.textContent || '').trim();
    if (!t || t.length > 30 || !ffTexts[t]) return;
    var post = btn.closest(ff.postSelector);
    // Geen post gevonden, of een container met meerdere posts erin: niets verbergen.
    if (!post || post.querySelector(ff.postSelector)) { ffUnmatched++; return; }
    if (!post.hasAttribute('data-sv-hidden')) { ffHidden++; hideEl(post); }
  }

  function applyFeedFilterIn(root) {
    if (!root || !onFeed()) return;
    if (root.nodeType === 3) root = root.parentElement;
    if (!root || root.nodeType !== 1) return;
    var sel = 'button,[role="button"]';
    if (root.matches && root.matches(sel)) checkFeedButton(root);
    var buttons = root.querySelectorAll(sel);
    for (var i = 0; i < buttons.length; i++) checkFeedButton(buttons[i]);
    if (root.closest) { var up = root.closest(sel); if (up && up !== root) checkFeedButton(up); }
  }

  // ---------- 2c. Einde van de feed ----------
  // Staan er onderaan de feed `endAfterHidden` verborgen posts achter elkaar, dan zijn de posts
  // van gevolgde accounts op en levert de site alleen nog voorgestelde posts. Die hebben hoogte
  // nul, dus het laadpunt van de site blijft in beeld en de site blijft ophalen. Daarom:
  //  - de eerste post van die rij wordt een hoog, onzichtbaar blok: het laadpunt schuift ver weg;
  //  - verder scrollen dan dat blok kan niet (terugzetten);
  //  - op die plek staat een eigen eindkaart.
  // Niet op de echte site gecontroleerd; `__SV_state().feedFilter` laat zien wat er gebeurt.

  var END_SPACER_PX = 6000;  // zo ver schuift het laadpunt van de site naar beneden
  var END_ROOM_PX = 240;     // ruimte onderaan het scherm voor de eindkaart
  var END_PROPS = ['visibility', 'pointer-events', 'height', 'min-height', 'overflow'];
  var endAfter = ff && ff.endAfterHidden > 0 ? ff.endAfterHidden : 0;
  var feedEnd = { ended: false, shown: false, el: null, card: null, raf: 0, listening: false };

  // De rij verborgen posts onderaan de feed: de eerste daarvan en het aantal.
  function trailingHiddenRun() {
    var posts = document.querySelectorAll(ff.postSelector);
    var first = null;
    var count = 0;
    for (var i = posts.length - 1; i >= 0; i--) {
      if (!posts[i].hasAttribute('data-sv-hidden')) break;
      first = posts[i];
      count++;
    }
    return { first: first, count: count };
  }

  function clearSpacer() {
    var el = feedEnd.el;
    feedEnd.el = null;
    if (!el) return;
    el.removeAttribute('data-sv-feed-end');
    END_PROPS.forEach(function (p) { el.style.removeProperty(p); });
    el.style.setProperty('display', 'none', 'important'); // het blijft een verborgen post
  }

  function setSpacer(el) {
    if (feedEnd.el === el) return;
    clearSpacer();
    feedEnd.el = el;
    if (!el) return;
    el.setAttribute('data-sv-feed-end', '1');
    var vids = el.getElementsByTagName('video');
    for (var i = 0; i < vids.length; i++) { try { vids[i].pause(); } catch (e) {} vids[i].muted = true; }
    var s = el.style;
    s.setProperty('display', 'block', 'important');
    s.setProperty('visibility', 'hidden', 'important');
    s.setProperty('pointer-events', 'none', 'important');
    s.setProperty('height', END_SPACER_PX + 'px', 'important');
    s.setProperty('min-height', END_SPACER_PX + 'px', 'important');
    s.setProperty('overflow', 'hidden', 'important');
  }

  // In een span: alleen zo kan de letter van de kaart meegroeien en toch een maximum hebben.
  function setCardText(card, text) {
    var span = card.firstChild || card.appendChild(document.createElement('span'));
    if (span.textContent !== text) span.textContent = text;
  }

  function hideEndCard() {
    if (feedEnd.card) feedEnd.card.style.display = 'none';
  }

  function showEndCard(top) {
    var c = feedEnd.card;
    if (!c) {
      c = document.createElement('div');
      c.id = 'sv-feed-end';
      c.setAttribute('role', 'status');
      setCardText(c, ff.endText || '');
      feedEnd.card = c;
    }
    if (!c.isConnected) document.documentElement.appendChild(c);
    c.style.top = Math.round(top) + 'px';
    c.style.display = 'block';
    // Pas nu voorlezen: 'feedEnd' komt al als het einde geladen is, soms ver onder het scherm.
    // De code zegt welke tekst er op de kaart staat; de tekst zelf kent Swift.
    if (!feedEnd.shown) { feedEnd.shown = true; post({ type: 'feedEndShown', code: 'endText' }); }
  }

  // Eindkaart op zijn plek zetten en voorkomen dat je de lege ruimte in scrolt.
  function positionEnd() {
    var el = feedEnd.el;
    if (!el || !el.isConnected || !onFeed()) { hideEndCard(); return; }
    var h = viewportH();
    var top = el.getBoundingClientRect().top;
    if (top >= h) { hideEndCard(); return; }
    var limit = h - END_ROOM_PX;
    if (top < limit) {
      var sc = scrollContainerOf(el) || document.scrollingElement || document.documentElement;
      if (sc && sc.scrollTop > 0) {
        sc.scrollTop = Math.max(0, sc.scrollTop + (top - limit));
        top = el.getBoundingClientRect().top;
      }
    }
    showEndCard(Math.max(top + 12, 12));
  }

  function onEndScroll() {
    if (feedEnd.raf) return;
    var run = function () { feedEnd.raf = 0; positionEnd(); };
    feedEnd.raf = window.requestAnimationFrame ? window.requestAnimationFrame(run) : setTimeout(run, 16);
  }

  function listenEndScroll(on) {
    if (feedEnd.listening === on) return;
    feedEnd.listening = on;
    document[on ? 'addEventListener' : 'removeEventListener']('scroll', onEndScroll, { capture: true, passive: true });
  }

  function resetFeedEnd() {
    clearSpacer();
    hideEndCard();
    listenEndScroll(false);
    feedEnd.ended = false;
    feedEnd.shown = false;
  }

  function updateFeedEnd() {
    if (!endAfter) return;
    if (!onFeed()) { hideEndCard(); return; }
    if (!feedEnd.ended) {
      var run = trailingHiddenRun();
      if (run.count < endAfter) return;
      feedEnd.ended = true;
      setSpacer(run.first);
      listenEndScroll(true);
      post({ type: 'feedEnd' });
    } else if (!feedEnd.el || !feedEnd.el.isConnected) {
      // De site heeft het blok uit de pagina gehaald (lange feed): opnieuw aanleggen.
      feedEnd.el = null;
      setSpacer(trailingHiddenRun().first);
    }
    positionEnd();
  }

  // ---------- 3. Volgpoort ----------

  var fg = cfg.followGate || null;
  var fgRes = fg ? regexes(fg.pathPatterns) : [];
  var followSet = fg ? toSet(fg.followTexts) : {};
  var followedSet = fg ? toSet(fg.followedTexts) : {};
  var gate = { path: null, since: 0, lockKey: null, card: null, timer: null };

  // 'stranger' (Volgen-knop), 'followed' (Volgend/Aangevraagd), 'self' (eigen profiel) of 'unknown'.
  function relationState() {
    if (fg.selfSelector && document.querySelector(fg.selfSelector)) return 'self';
    var buttons = document.querySelectorAll('button,[role="button"]');
    for (var i = 0; i < buttons.length; i++) {
      var t = (buttons[i].textContent || '').trim();
      if (!t || t.length > 30) continue;
      // De eerste relatieknop in de pagina hoort bij de kop van het profiel of de post;
      // "Volgen"-knoppen bij voorgestelde accounts staan daar altijd onder.
      if (followSet[t]) return 'stranger';
      if (followedSet[t]) return 'followed';
    }
    return 'unknown';
  }

  function lockCss(rawPath) {
    var m = rawPath.match(/\/(?:p|reel|tv)\/([A-Za-z0-9_-]+)/);
    var keep = m ? ':not([href*="/' + m[1] + '/"])' : '';
    var selectors = fg.hidePostLinks.map(function (s) { return s + keep; }).concat(fg.hideAlways);
    return selectors.join(',') + '{display:none!important}';
  }

  function setLock(rawPath) {
    var key = rawPath || null;
    if (key === gate.lockKey) return;
    gate.lockKey = key;
    styleEl('sv-lock').textContent = key ? lockCss(key) : '';
  }

  // Blijvende uitleg zolang een profiel of post is afgeschermd; anders lijkt de pagina kapot.
  function showGateCard(on) {
    var c = gate.card;
    if (!on) { if (c && c.parentNode) c.parentNode.removeChild(c); return; }
    if (!c) {
      c = document.createElement('div');
      c.id = 'sv-gate-card';
      c.setAttribute('role', 'status');
      setCardText(c, fg.message);
      gate.card = c;
    }
    if (!c.isConnected) document.documentElement.appendChild(c);
  }

  function updateFollowGate() {
    if (!fg) return;
    var raw = location.pathname;
    var p = norm(raw);
    if (startsWithAny(p, fg.exemptPathPrefixes) || !matchesAny(p, fgRes)) {
      gate.path = null;
      setLock(null);
      showGateCard(false);
      return;
    }
    if (gate.path !== raw) { gate.path = raw; gate.since = Date.now(); }

    var rel = relationState();
    // Alleen op profielen: een losse post of gedeelde reel is zelf wel te zien.
    showGateCard(rel === 'stranger' && !/\/(p|reel|tv)\//.test(p));
    if (rel === 'stranger') {
      setLock(raw);
    } else if (rel === 'followed' || rel === 'self') {
      setLock(null);
    } else if (Date.now() - gate.since < GATE_PENDING_MS) {
      // Kop nog niet geladen: content alvast verborgen houden, straks opnieuw kijken.
      setLock(raw);
      if (!gate.timer) {
        gate.timer = setTimeout(function () { gate.timer = null; updateFollowGate(); }, GATE_PENDING_MS + 50);
      }
    } else {
      setLock(null); // status blijft onbekend (andere taal?): niet alles dichtgooien
    }
  }

  // ---------- 3b. Zoeken zonder herladen ----------
  // Verkennen is dicht, maar het zoekveld zit op dezelfde pagina. Een tik op Verkennen ging eerst
  // via een volledige lading naar het zoekscherm: heel Instagram opnieuw, een paar seconden wachten.
  // Nu wisselt de site zelf van pagina en blijft het raster onzichtbaar (visibility, zodat het zijn
  // hoogte houdt en de site niet blijft bijladen). Een MutationObserver loopt vóór het tekenen, dus
  // het raster komt ook niet even in beeld. Dat er een zoekveld op die pagina staat, is niet op de
  // echte site gecontroleerd; vandaar het vangnet: geen veld, dan alsnog de volledige lading.
  // De site wisselt het adres al voordat de nieuwe pagina er staat (gezien op de simulator). Het
  // vangnet wacht dus tot het raster er is, en geeft het bij een trage verbinding pas laat op.

  var SEARCH_WAIT_MS = 2500;
  var SEARCH_POLL_MS = 500;
  var SEARCH_GIVE_UP_MS = 8000;
  var SEARCH_NEW_LINKS = 6;    // zoveel nieuwe links: de nieuwe pagina staat er
  var sip = cfg.searchInPlace || null;
  var search = { on: false, timer: null, since: 0, old: null, result: 'nvt' };
  var coverCss = sip ? sip.coverSelectors.join(',') + '{visibility:hidden!important;pointer-events:none!important}' : '';
  // Profielfoto's bij zoekresultaten: alleen zolang er iets in het zoekveld staat. Niet eerder, want
  // tegels in het raster linken niet altijd naar /p/ of /reel/ (uitgelogd gezien op 23-12).
  var showCss = sip ? '\n' + sip.showSelectors.join(',') + '{visibility:visible!important;pointer-events:auto!important}' : '';

  function checkSearchInput() {
    search.timer = null;
    if (!search.on || norm(location.pathname) !== sip.path) return;
    if (document.querySelector(sip.inputSelector)) { search.result = 'werkt'; return; }
    var links = document.getElementsByTagName('a');
    var fresh = 0;
    for (var i = 0; i < links.length; i++) if (!search.old.has(links[i])) fresh++;
    if (fresh < SEARCH_NEW_LINKS && Date.now() - search.since < SEARCH_GIVE_UP_MS) {
      search.timer = setTimeout(checkSearchInput, SEARCH_POLL_MS);
      return;
    }
    search.result = 'geen zoekveld';
    post({ type: 'searchFallback' });
  }

  function searchCss() {
    var input = document.querySelector(sip.inputSelector);
    return coverCss + (input && input.value ? showCss : '');
  }

  if (sip) document.addEventListener('input', function () {
    if (search.on) styleEl('sv-search').textContent = searchCss();
  }, true);

  function updateSearchCover() {
    if (!sip) return;
    var on = norm(location.pathname) === sip.path;
    if (on === search.on) return;
    search.on = on;
    styleEl('sv-search').textContent = on ? searchCss() : '';
    if (search.timer) { clearTimeout(search.timer); search.timer = null; }
    if (on) { search.since = Date.now(); search.old = new WeakSet(document.getElementsByTagName('a')); search.timer = setTimeout(checkSearchInput, SEARCH_WAIT_MS); }
  }

  // ---------- 4. Videobewaking ----------

  var vg = cfg.videoGuard || null;
  var vgPage = vg ? regexes(vg.pagePatterns) : [];
  var guard = { path: null, anchor: null, blocked: new WeakSet(), visible: new Set(), lastSeen: 0, lastPost: 0 };
  var observedVideos = new WeakSet();
  var io = null;

  // 'page': de hele pagina is een losse video (/reel/...): elke andere video is doorswipen.
  // 'overlay': in DM's opent een reel in een viewer; daar telt alleen doorswipen
  // vlak na de vorige video, niet de viewer sluiten en een andere reel openen.
  function guardMode() {
    var p = norm(location.pathname);
    if (startsWithAny(p, vg.exemptPathPrefixes)) return null;
    if (matchesAny(p, vgPage)) return 'page';
    if (startsWithAny(p, vg.overlayPathPrefixes)) return 'overlay';
    return null;
  }

  function resetGuardIfMoved() {
    if (guard.path === location.pathname) return;
    guard.path = location.pathname;
    guard.anchor = null;
    guard.blocked = new WeakSet();
    guard.visible = new Set();
    guard.lastSeen = 0;
    releaseProtection();
  }

  function viewportH() {
    return window.innerHeight || document.documentElement.clientHeight || 0;
  }

  // Alleen schermvullende video's tellen; voorvertoningen in een chat niet.
  function isTall(rect) {
    var h = viewportH();
    return h > 0 && rect.height >= h * 0.5;
  }

  function guardedRecently() {
    var seen = false;
    guard.visible.forEach(function (v) {
      if (v.isConnected) seen = true; else guard.visible.delete(v);
    });
    return seen || Date.now() - guard.lastSeen < RECENT_MS;
  }

  function isHorizontalMove(rect) {
    var a = guard.anchor;
    if (!a || !a.isConnected) return false;
    var r = a.getBoundingClientRect();
    return Math.abs(rect.left - r.left) > Math.abs(rect.top - r.top);
  }

  function setAnchor(v, mode) {
    guard.anchor = v;
    guard.blocked = new WeakSet();
    guard.visible = new Set([v]);
    applyProtection(mode);
  }

  function stopVideo(v) {
    guard.blocked.add(v);
    guard.visible.add(v);
    try { v.pause(); } catch (e) {}
    v.muted = true;
    var a = guard.anchor;
    var leave = !(a && a.isConnected);
    if (!leave) {
      if (prot.anchor === a) mask(slideOf(v));
      try { a.scrollIntoView({ block: 'center', inline: 'nearest' }); } catch (e) {}
    }
    var now = Date.now();
    if (leave || now - guard.lastPost > POST_THROTTLE_MS) {
      guard.lastPost = now;
      post({ type: 'swipeBlocked', leave: leave });
    }
  }

  function consider(v, mode, rect) {
    if (v === guard.anchor) { guard.visible.add(v); applyProtection(mode); return; }
    if (guard.blocked.has(v)) { stopVideo(v); return; }
    if (!guard.anchor) { setAnchor(v, mode); return; }

    var swipe = mode === 'page' || (guard.anchor.isConnected && guardedRecently());
    if (swipe && isHorizontalMove(rect)) swipe = false; // opzij bladeren (carrousel) mag
    if (swipe) stopVideo(v); else setAnchor(v, mode);
  }

  function onIntersect(entries) {
    var mode = guardMode();
    resetGuardIfMoved();
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i];
      var v = e.target;
      if (!e.isIntersecting || e.intersectionRatio === 0) {
        if (guard.visible.delete(v)) guard.lastSeen = Date.now();
        // DM-viewer dicht of weggeveegd: afscherming na korte tijd opheffen.
        if (v === guard.anchor && mode === 'overlay') scheduleRelease();
        continue;
      }
      if (!mode) { if (e.intersectionRatio >= 0.6) watchStray(v, e.boundingClientRect); continue; }
      if (!isTall(e.boundingClientRect)) continue;
      if (e.intersectionRatio >= 0.6) consider(v, mode, e.boundingClientRect);
      else if (v === guard.anchor || guard.blocked.has(v)) guard.visible.add(v);
    }
  }

  function observeVideosIn(root) {
    if (!io || !root || root.nodeType !== 1) return;
    var list = root.tagName === 'VIDEO' ? [root] : root.getElementsByTagName('video');
    for (var i = 0; i < list.length; i++) {
      if (!observedVideos.has(list[i])) {
        observedVideos.add(list[i]);
        io.observe(list[i]);
      }
    }
  }

  if (vg) {
    if ('IntersectionObserver' in window) {
      io = new IntersectionObserver(onIntersect, { threshold: [0, 0.6] });
    }
    // Vangnet als de zichtbaarheid gemist is: afspelen van een andere video.
    document.addEventListener('play', function (e) {
      var v = e.target;
      if (!v || v.tagName !== 'VIDEO') return;
      var mode = guardMode();
      if (!mode) return;
      resetGuardIfMoved();
      var rect = v.getBoundingClientRect();
      if (isTall(rect)) consider(v, mode, rect);
    }, true);
  }

  // ---------- 4b. Afscherming rond de geopende video ----------
  // Preventief, zodat de volgende video niet eens even in beeld komt:
  //  - scrollslot: de scrollcontainer van de geopende video kan niet verticaal scrollen
  //    (overflow dicht plus touchmove tegenhouden). In de DM-viewer mag de vinger omlaag
  //    (sluiten), alleen omhoog (volgende) is dicht. Een binnenvak dat zelf scrolt
  //    (bijv. reacties) blijft werken.
  //  - maskeren: andere video's en slides boven of onder de geopende video zijn onzichtbaar,
  //    niet aan te tikken en stil. Opzij (carrousel) blijft zichtbaar.
  // Het terugscrollen in stopVideo blijft het vangnet als dit toch lekt.

  var prot = { anchor: null, mode: null, lockEl: null, lockPrev: null, masked: [], releaseTimer: null };
  var touch = null;

  function canScrollY(el) {
    var cs;
    try { cs = window.getComputedStyle(el); } catch (e) { return false; }
    var o = cs && cs.overflowY;
    return (o === 'auto' || o === 'scroll' || o === 'overlay') && el.scrollHeight > el.clientHeight + 1;
  }

  function scrollContainerOf(v) {
    for (var el = v.parentElement; el && el !== document.body && el !== document.documentElement; el = el.parentElement) {
      if (canScrollY(el)) return el;
    }
    return null;
  }

  // Boven of onder de geopende video (niet ernaast) en niet op dezelfde plek.
  function verticallyApart(el, ar) {
    var r = el.getBoundingClientRect();
    if (!r || (r.width === 0 && r.height === 0)) return false;
    var dy = Math.abs(r.top - ar.top);
    return dy > 1 && dy > Math.abs(r.left - ar.left);
  }

  // Binnen dit element blijft het maskeren: in DM's de viewer, op een reelpagina de hele pagina.
  function maskBound() {
    if (prot.lockEl && prot.lockEl !== document.documentElement && prot.lockEl !== document.body) return prot.lockEl;
    return prot.mode === 'page' ? document.body : null;
  }

  // Het grootste stuk rond v dat de geopende video niet bevat (de "slide" van v).
  function slideOf(v) {
    var a = prot.anchor;
    var bound = maskBound();
    if (!a || !bound || !bound.contains(v)) return v;
    var el = v;
    while (el.parentElement && el.parentElement !== bound && !el.parentElement.contains(a)) el = el.parentElement;
    return el;
  }

  function saveProp(el, name) {
    return { v: el.style.getPropertyValue(name), p: el.style.getPropertyPriority(name) };
  }

  function restoreProp(el, name, saved) {
    if (saved && saved.v) el.style.setProperty(name, saved.v, saved.p);
    else el.style.removeProperty(name);
  }

  function mask(el) {
    if (!el || el.nodeType !== 1 || el.hasAttribute('data-sv-masked')) return;
    if (prot.anchor && el.contains(prot.anchor)) return; // nooit de geopende video zelf
    el.setAttribute('data-sv-masked', '1');
    prot.masked.push({ el: el, vis: saveProp(el, 'visibility'), pe: saveProp(el, 'pointer-events') });
    el.style.setProperty('visibility', 'hidden', 'important');
    el.style.setProperty('pointer-events', 'none', 'important');
  }

  function unmaskAll() {
    prot.masked.forEach(function (m) {
      m.el.removeAttribute('data-sv-masked');
      restoreProp(m.el, 'visibility', m.vis);
      restoreProp(m.el, 'pointer-events', m.pe);
    });
    prot.masked = [];
  }

  function quiet(v) {
    try { if (!v.paused) v.pause(); } catch (e) {}
    v.muted = true;
    v.removeAttribute('autoplay');
    try { v.preload = 'none'; } catch (e) {}
  }

  // Slides zonder video (nog alleen een miniatuur): hoge broers boven of onder het anker.
  function maskSiblingSlides(ar) {
    var bound = maskBound();
    if (!bound) return;
    var h = viewportH();
    var el = prot.anchor;
    for (var d = 0; d < MAX_DEPTH && el && el !== bound; d++) {
      var parent = el.parentElement;
      if (!parent || parent === document.body || parent === document.documentElement) break;
      var sibs = parent.children;
      for (var i = 0; i < sibs.length; i++) {
        var s = sibs[i];
        if (s === el || s.contains(prot.anchor)) continue;
        if (s.getBoundingClientRect().height >= h * 0.5 && verticallyApart(s, ar)) mask(s);
      }
      if (parent === bound) break;
      el = parent;
    }
  }

  function refreshMasks() {
    var a = prot.anchor;
    if (!a || !a.isConnected) return;
    var ar = a.getBoundingClientRect();
    var vids = document.getElementsByTagName('video');
    for (var i = 0; i < vids.length; i++) {
      var v = vids[i];
      if (v === a) continue;
      if (prot.mode === 'overlay' && !isTall(v.getBoundingClientRect())) continue;
      if (!verticallyApart(v, ar)) continue;
      quiet(v);
      mask(slideOf(v));
    }
    maskSiblingSlides(ar);
  }

  function lockScroll(a, mode) {
    var c = scrollContainerOf(a);
    if (mode === 'overlay') {
      // Alleen een (bijna) schermvullende viewer; een hoge video in de chat zelf niet,
      // anders zou de chat niet meer scrollen.
      if (!c || a.getBoundingClientRect().height < viewportH() * LOCK_MIN_OVERLAY) return;
    } else if (!c) {
      c = document.scrollingElement || document.documentElement;
    }
    prot.lockEl = c;
    prot.lockPrev = { o: saveProp(c, 'overflow-y'), ob: saveProp(c, 'overscroll-behavior') };
    c.style.setProperty('overflow-y', 'hidden', 'important');
    c.style.setProperty('overscroll-behavior', 'none', 'important');
    listenTouches(true);
  }

  function applyProtection(mode) {
    var a = guard.anchor;
    if (!mode || !a || !a.isConnected) return;
    if (prot.releaseTimer) { clearTimeout(prot.releaseTimer); prot.releaseTimer = null; }
    if (prot.anchor !== a) {
      releaseProtection();
      prot.anchor = a;
      prot.mode = mode;
      lockScroll(a, mode);
    }
    refreshMasks();
  }

  function releaseProtection() {
    if (prot.releaseTimer) { clearTimeout(prot.releaseTimer); prot.releaseTimer = null; }
    if (prot.lockEl) {
      restoreProp(prot.lockEl, 'overflow-y', prot.lockPrev.o);
      restoreProp(prot.lockEl, 'overscroll-behavior', prot.lockPrev.ob);
      prot.lockEl = null;
      prot.lockPrev = null;
      listenTouches(false);
    }
    unmaskAll();
    prot.anchor = null;
    prot.mode = null;
    touch = null;
  }

  function scheduleRelease() {
    if (prot.releaseTimer || !prot.anchor) return;
    prot.releaseTimer = setTimeout(function () {
      prot.releaseTimer = null;
      if (guard.anchor && guard.visible.has(guard.anchor)) return;
      releaseProtection();
    }, RECENT_MS + 50);
  }

  // Na DOM-wijzigingen: nieuwe slides maskeren, of opheffen als de video weg is.
  function maintainProtection() {
    if (!prot.anchor) return;
    if (!prot.anchor.isConnected || !guardMode()) { releaseProtection(); return; }
    refreshMasks();
  }

  // Kan een binnenvak tussen el en stop zelf in deze richting scrollen (bijv. reacties)?
  function innerScrollable(el, stop, dy) {
    for (; el && el !== stop && el.nodeType === 1; el = el.parentElement) {
      if (!canScrollY(el)) continue;
      if (dy < 0 ? el.scrollTop + el.clientHeight < el.scrollHeight - 1 : el.scrollTop > 0) return true;
    }
    return false;
  }

  function onTouchStart(e) {
    var t = e.touches && e.touches[0];
    touch = t && e.touches.length === 1 ? { x: t.clientX, y: t.clientY, target: e.target } : null;
  }

  function onTouchMove(e) {
    var c = prot.lockEl;
    if (!c || !touch || !e.cancelable) return;
    if (!c.isConnected) { releaseProtection(); return; }
    var t = e.touches && e.touches[0];
    if (!t) return;
    var dx = t.clientX - touch.x;
    var dy = t.clientY - touch.y;
    if (Math.abs(dy) < MIN_MOVE_PX || Math.abs(dx) >= Math.abs(dy)) return; // horizontaal mag
    if (prot.mode === 'overlay' && dy > 0) return; // vinger omlaag: viewer sluiten mag
    var target = touch.target && touch.target.nodeType === 1 ? touch.target : (touch.target && touch.target.parentElement);
    if (!target || !c.contains(target)) return;
    if (innerScrollable(target, c, dy)) return;
    e.preventDefault();
  }

  // Alleen luisteren zolang er iets op slot zit: een niet-passieve touchmove maakt
  // scrollen elders (zoals de feed) anders trager.
  function listenTouches(on) {
    var f = on ? 'addEventListener' : 'removeEventListener';
    document[f]('touchstart', onTouchStart, { capture: true, passive: true });
    document[f]('touchmove', onTouchMove, { capture: true, passive: false });
  }

  window.__SV_state = function () {
    return {
      path: location.pathname,
      gateLocked: gate.lockKey,
      relation: fg ? relationState() : null,
      guardMode: vg ? guardMode() : null,
      hasAnchor: !!guard.anchor,
      scrollLocked: !!prot.lockEl,
      masked: prot.masked.length,
      ready: readySent,
      feedFilter: ff ? { onFeed: onFeed(), hidden: ffHidden, unmatched: ffUnmatched, ended: feedEnd.ended, spacer: !!feedEnd.el } : null
    };
  };

  // ---------- 6. Klaar-signaal ----------
  // Na het laden van de HTML toont de site eerst nog een eigen opstartscherm, terwijl haar
  // JavaScript laadt. Swift laat zijn eigen laadscherm staan tot hier 'ready' komt: zodra er
  // echte inhoud is (navigatie, hoofdinhoud, een post of het inlogformulier), of uiterlijk
  // READY_AFTER_LOAD_MS na het load-event. Welke elementen Instagram gebruikt, is niet op de
  // echte site gecontroleerd; Swift heeft daarom ook een eigen maximum.

  var READY_SELECTOR = 'main,nav,[role="main"],[role="navigation"],article,form';
  var READY_AFTER_LOAD_MS = 1500;
  var readySent = false;

  function sendReady() {
    if (readySent) return;
    readySent = true;
    post({ type: 'ready' });
  }

  function hasContent() {
    return !!document.body && !!document.body.querySelector(READY_SELECTOR);
  }

  function checkReady() {
    if (!readySent && hasContent()) sendReady();
  }

  window.addEventListener('load', function () { setTimeout(sendReady, READY_AFTER_LOAD_MS); });

  // ---------- 7. Zelfcontrole ----------
  // Verandert Instagram zijn pagina's, dan herkent het filter iets niet meer en laat het stil alles
  // door. Kijken of een selector nog iets vindt is niet genoeg: posts kunnen nog herkend worden
  // terwijl de Volgen-knop anders heet. Daarom kijkt de controle vooral naar het resultaat: wat
  // staat er groot in beeld dat er niet hoort te staan?
  // Per bezochte pagina en per onderdeel hooguit één oordeel aan Swift, en alleen als er genoeg op de
  // pagina staat om te oordelen (geen oordeel bij een trage verbinding of een foutpagina):
  //   ok: true   werkt        ok: false  werkt niet        quiet: true  niets te filteren gezien
  // Er gaan alleen vaste codes mee, nooit namen, teksten of paden, en alles blijft op het toestel.
  // De drempels zijn niet op de echte site gecontroleerd.

  var HEALTH_STEPS = env.healthSteps || [6000, 6000, 12000]; // kijken na 6, 12 en 24 s
  var ENOUGH_POSTS = 8;        // zoveel posts gezien: genoeg voor een oordeel over voorgestelde posts
  var ENOUGH_WAIT_MS = 1000;
  var SAME_LABEL_POSTS = 3;    // dezelfde onbekende knop boven zoveel posts: een nieuwe Volgen-knop
  var LOOSE_MEDIA = 3;         // zoveel grote beelden onder elkaar buiten een herkende post
  var STRAY_VIDEOS = 3;        // zoveel schermvullende video's onder elkaar op een onbekende pagina
  var MEDIA = 'img,video,[style*="background-image"]';
  var PROFILE_LINK = /^\/[^\/]+\/?$/;
  var hc = cfg.health || {};
  var ignoredLabels = toSet(hc.ignoreLabels);
  var health = { path: null, timer: null, soon: null, step: 0, sent: {}, seen: new WeakSet(), posts: 0, hidden: false };
  var stray = { section: null, last: null, count: 0, seen: new WeakSet(), sent: false };

  function loggedOut() {
    return !!document.querySelector('input[type="password"],a[href*="/accounts/login"]');
  }

  function verdict(area, result) {
    var had = health.sent[area];
    // "Niets gezien" is voorlopig: laadt er later in het bezoek wel iets, dan telt dat.
    if (had !== undefined && (had !== 'quiet' || result === 'quiet')) return;
    health.sent[area] = result;
    if (area === 'script' && result === false) return; // al gemeld door guarded
    post(result === 'quiet' ? { type: 'health', area: area, ok: true, quiet: true } : { type: 'health', area: area, ok: result });
  }

  // Zichtbare beelden van minstens dit formaat, met hun plek.
  function bigMedia(root, minWidth, minHeight) {
    var out = [];
    var list = root.querySelectorAll(MEDIA);
    for (var i = 0; i < list.length; i++) {
      var r = list[i].getBoundingClientRect();
      if (r.width < minWidth || r.height < minHeight) continue;
      if (window.getComputedStyle(list[i]).visibility !== 'visible') continue;
      out.push({ el: list[i], top: r.top, left: r.left });
    }
    return out;
  }

  // Grote beelden onder elkaar die niet in een herkende post zitten (naast elkaar telt als één).
  function looseMedia() {
    var tops = [];
    bigMedia(document.body, window.innerWidth * 0.6, 150).forEach(function (m) {
      if (m.el.closest(ff.postSelector)) return;
      if (tops.every(function (t) { return Math.abs(t - m.top) >= 150; })) tops.push(m.top);
    });
    return tops.length;
  }

  // Een raster van foto's: minstens twee rijen met minstens twee beelden. Eén rij is geen raster
  // (voorgestelde accounts), en een beeld dat naar een profiel linkt is een profielfoto.
  function showsGrid(root) {
    var rows = {};
    bigMedia(root, window.innerWidth * 0.25, 80).forEach(function (m) {
      var a = m.el.closest('a[href]');
      if (a && PROFILE_LINK.test(a.getAttribute('href'))) return;
      var row = Math.round(m.top / 20);
      (rows[row] = rows[row] || {})[Math.round(m.left / 20)] = true;
    });
    return Object.keys(rows).filter(function (k) { return Object.keys(rows[k]).length >= 2; }).length >= 2;
  }

  // Staat boven het beeld van meerdere posts dezelfde onbekende knop? Zo valt een hernoemde
  // Volgen-knop op zonder dat we de nieuwe tekst hoeven te kennen. Een accountnaam telt niet mee.
  function repeatedLabel() {
    var posts = document.querySelectorAll(ff.postSelector);
    var counts = Object.create(null);
    for (var i = 0; i < posts.length; i++) {
      var p = posts[i];
      if (p.hasAttribute('data-sv-hidden') || p.querySelector(ff.postSelector)) continue;
      var big = bigMedia(p, window.innerWidth * 0.6, 150)[0];
      if (!big) continue;
      var inPost = Object.create(null);
      var buttons = p.querySelectorAll('button,[role="button"]');
      for (var j = 0; j < buttons.length; j++) {
        var b = buttons[j];
        if (!(b.compareDocumentPosition(big.el) & 4) || b.contains(big.el)) break; // vanaf het beeld
        var t = (b.textContent || '').trim();
        if (!t || t.length > 30 || inPost[t] || ignoredLabels[t] || ffTexts[t] || !/[^\d\s.,:]/.test(t)) continue;
        if (b.closest('a[href]') || linksTo(p, t)) continue;
        inPost[t] = true;
        counts[t] = (counts[t] || 0) + 1;
        if (counts[t] >= SAME_LABEL_POSTS) return true;
      }
    }
    return false;
  }

  function linksTo(root, name) {
    var links = root.querySelectorAll('a[href]');
    for (var i = 0; i < links.length; i++) {
      if (norm(links[i].getAttribute('href')) === '/' + name.toLowerCase() + '/') return true;
    }
    return false;
  }

  // Bij elke verwerkte ronde op de feed: hoeveel nieuwe posts, en is er iets verborgen?
  function watchFeed() {
    if (!onFeed() || health.path !== location.pathname || (health.sent.suggested !== undefined && health.sent.suggested !== 'quiet')) return;
    var posts = document.querySelectorAll(ff.postSelector);
    for (var i = 0; i < posts.length; i++) {
      if (posts[i].hasAttribute('data-sv-hidden')) health.hidden = true;
      if (health.seen.has(posts[i])) continue;
      health.seen.add(posts[i]);
      health.posts++;
    }
    // Even wachten: de knoppen en beelden van de nieuwste posts staan er misschien nog niet.
    if (health.posts >= ENOUGH_POSTS && !health.soon && (health.hidden || health.sent.suggested === undefined)) health.soon = setTimeout(judgeSoon, ENOUGH_WAIT_MS);
  }

  function judgeSoon() {
    health.soon = null;
    if (onFeed() && health.path === location.pathname && !document.hidden && !loggedOut()) guarded('controle', judgeSuggested);
  }

  function judgeSuggested() {
    if (health.hidden) verdict('suggested', true);
    else if (repeatedLabel()) verdict('suggested', false);
    else if (health.posts >= ENOUGH_POSTS) verdict('suggested', 'quiet');
  }

  function judgeFeed() {
    var posts = document.querySelectorAll(ff.postSelector).length;
    var loose = looseMedia();
    if (loose >= LOOSE_MEDIA || (!posts && loose >= 2)) verdict('feed', false);
    else if (posts) verdict('feed', true);
    judgeSuggested();
  }

  function judgeProfile() {
    var main = document.querySelector('main,[role="main"]') || document.body;
    var rel = relationState();
    var single = /\/(p|reel|tv)\//.test(norm(location.pathname));
    if (rel !== 'unknown') verdict('profile', true);
    // Je eigen post heeft geen volgknop: op een losse post zegt "niets herkend" dus niets.
    else if (!single && hasTextButton(main)) verdict('profile', false);
    if (rel !== 'stranger' || single) return;
    if (showsGrid(main)) verdict('cover', false);
    else if (main.querySelector(fg.hidePostLinks.join(','))) verdict('cover', true);
  }

  function hasTextButton(root) {
    var buttons = root.querySelectorAll('button,[role="button"]');
    for (var i = 0; i < buttons.length; i++) if ((buttons[i].textContent || '').trim()) return true;
    return false;
  }

  function judgeSearch() {
    if (showsGrid(document.body)) verdict('search', false);
    else if (document.querySelector(sip.inputSelector) && document.querySelector(sip.coverSelectors.join(','))) verdict('search', true);
  }

  function judgeReel() {
    if (guard.anchor) { verdict('video', true); return; }
    var vids = document.getElementsByTagName('video');
    for (var i = 0; i < vids.length; i++) {
      var r = vids[i].getBoundingClientRect();
      if (isTall(r) && r.top < viewportH() * 0.3 && r.bottom > viewportH() * 0.5) { verdict('video', false); return; }
    }
  }

  // De knopteksten staan alleen in bepaalde talen in de regels. Pas een oordeel "onbekende taal" als
  // er ook niets herkend is.
  function judgeLanguage(last) {
    var lang = (document.documentElement.lang || '').toLowerCase().split('-')[0];
    if (!lang || !hc.languages) return;
    if (hc.languages.indexOf(lang) !== -1) { verdict('language', true); return; }
    if (onFeed()) {
      if (!health.hidden && (last || health.posts >= ENOUGH_POSTS) && health.posts) verdict('language', false);
    } else if (relationState() === 'unknown') verdict('language', false);
  }

  // Schermvullende video's onder elkaar op een pagina die geen feed, story, chat of losse post is:
  // waarschijnlijk staat de Reels-feed op een nieuw adres.
  function watchStray(v, rect) {
    var p = norm(location.pathname);
    // '/' apart: staat het feedfilter uit, dan is onFeed() daar niet waar.
    if (p === '/' || onFeed() || startsWithAny(p, vg.exemptPathPrefixes) || /\/(p|reel|tv)\//.test(p)) return;
    if (rect.height < viewportH() * 0.7) return;
    var section = p.split('/')[1];
    if (stray.section !== section) { stray.section = section; stray.last = null; stray.count = 0; stray.sent = false; stray.seen = new WeakSet(); }
    if (stray.sent || stray.seen.has(v)) return;
    stray.seen.add(v);
    if (stray.last && stray.last.isConnected && !verticallyApart(stray.last, rect)) return; // opzij bladeren
    stray.last = v;
    if (++stray.count >= STRAY_VIDEOS) { stray.sent = true; post({ type: 'health', area: 'swipe', ok: false }); }
  }

  function checkHealth() {
    health.timer = null;
    if (location.pathname !== health.path) return;
    var last = health.step === HEALTH_STEPS.length - 1;
    if (!document.hidden) {
      verdict('script', !Object.keys(stepErrors).length);
      if (!loggedOut() && document.body) guarded('controle', judge, last);
    }
    if (last) return;
    health.step++;
    health.timer = setTimeout(checkHealth, HEALTH_STEPS[health.step]);
  }

  function judge(last) {
    if (onFeed()) { judgeFeed(); judgeLanguage(last); }
    else if (sip && search.on) judgeSearch();
    else if (vg && guardMode() === 'page') judgeReel();
    else if (fg && gate.path === location.pathname) { judgeProfile(); judgeLanguage(last); }
  }

  function scheduleHealth() {
    if (health.path === location.pathname) return;
    health.path = location.pathname;
    health.step = 0;
    health.sent = {};
    health.posts = 0;
    health.hidden = false;
    if (health.timer) clearTimeout(health.timer);
    health.timer = setTimeout(checkHealth, HEALTH_STEPS[0]);
  }

  function pageKind() {
    var p = norm(location.pathname);
    if (onFeed()) return 'feed';
    if (vg && guardMode() === 'page') return 'reel';
    if (p.indexOf('/direct/') === 0) return 'berichten';
    if (p.indexOf('/stories/') === 0) return 'story';
    if (p.indexOf('/explore/') === 0) return 'zoeken';
    return fg && gate.path ? 'profiel of post' : 'overig';
  }

  // Voor "Deel controle" in de tab Zerophone. Alleen aantallen en vaste woorden.
  window.__SV_diagnose = function () {
    var count = function (sel) { return sel ? document.querySelectorAll(sel).length : 0; };
    return {
      pagina: pageKind(),
      taal: (document.documentElement.lang || '?').slice(0, 5),
      ingelogd: !loggedOut(),
      posts: count(ff && ff.postSelector),
      postsVerborgen: count('[data-sv-hidden]'),
      volgknopZonderPost: ffUnmatched,
      eindeFeed: feedEnd.ended,
      relatie: fg && gate.path ? relationState() : 'nvt',
      knoppen: count('button,[role="button"]'),
      videos: count('video'),
      hoofdvak: count('main,[role="main"]'),
      scrollslot: !!prot.lockEl,
      gemaskeerd: prot.masked.length,
      zoekenZonderHerladen: search.result,
      losseBeelden: ff && onFeed() ? looseMedia() : 'nvt',
      onbekendeKnopBovenPosts: ff && onFeed() ? repeatedLabel() : 'nvt',
      oordeel: Object.keys(health.sent).map(function (k) {
        return k + '=' + (health.sent[k] === 'quiet' ? 'niets gezien' : health.sent[k] ? 'ja' : 'nee');
      }).join(' ') || 'nog geen',
      fouten: Object.keys(stepErrors).join(' ') || 'geen'
    };
  };

  // ---------- verwerking van DOM-wijzigingen ----------

  var queue = [];
  var fullPass = true;
  var timer = null;
  var lastFlush = 0;

  function enqueue(node) {
    if (fullPass) return;
    if (queue.length >= MAX_QUEUE) { fullPass = true; queue = []; return; }
    queue.push(node);
  }

  function schedule() {
    if (timer) return;
    timer = setTimeout(flush, Math.max(0, THROTTLE_MS - (Date.now() - lastFlush)));
  }

  function filterIn(root) {
    guarded('teksten', applyTextRulesIn, root);
    guarded('feedfilter', applyFeedFilterIn, root);
    guarded('video', observeVideosIn, root);
  }

  function flush() {
    if (timer) clearTimeout(timer);
    timer = null;
    lastFlush = Date.now();
    guarded('stijl', ensureStyle);
    guarded('zoom', lockZoom);
    if (fullPass) {
      if (document.body) {
        fullPass = false;
        queue = [];
        filterIn(document.body);
      }
    } else {
      var roots = queue;
      queue = [];
      for (var i = 0; i < roots.length; i++) {
        if (!roots[i].isConnected) continue;
        filterIn(roots[i]);
      }
    }
    report();
    guarded('klaar', checkReady);
    guarded('einde', updateFeedEnd);
    guarded('volgpoort', updateFollowGate);
    guarded('video', maintainProtection);
    guarded('controle', watchFeed);
  }

  // ---------- 5. Routes en klikken ----------

  var lastReported = null;
  function report() {
    if (location.pathname === lastReported) return;
    lastReported = location.pathname;
    post({ type: 'route', path: location.pathname });
  }

  function onRouteChange() {
    guarded('zoeken', updateSearchCover);
    report();
    scheduleHealth();
    guarded('volgpoort', updateFollowGate);
    // Terug op de feed: bestaande posts opnieuw nalopen (Instagram hergebruikt soms de DOM).
    if (onFeed()) guarded('feedfilter', applyFeedFilterIn, document.body);
    // Feed opnieuw opgebouwd (het blok is weg): opnieuw tellen. Anders alleen de kaart bijwerken.
    if (feedEnd.ended && (!feedEnd.el || !feedEnd.el.isConnected)) resetFeedEnd();
    guarded('einde', updateFeedEnd);
    // Andere pagina: slot en maskers direct eraf, anders blijft bijv. de feed op slot staan.
    if (vg) resetGuardIfMoved();
  }

  // Swift roept dit aan bij elke wijziging van webView.url (zie boven: pushState van de site is
  // vanuit deze wereld niet te zien).
  window.__SV_route = onRouteChange;
  window.addEventListener('popstate', function () { setTimeout(onRouteChange, 0); });

  // Klikken op geblokkeerde links al tegenhouden voordat de pagina wisselt.
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a) return;
    var url;
    try { url = new URL(a.getAttribute('href'), location.href); } catch (err) { return; }
    if (url.host !== location.host) return;
    var verdict = classify(url.pathname);
    if (verdict.action === 'allow') return;
    // De site wisselt zelf, zie 3b. Uitgelogd heeft die pagina geen zoekveld: dan de oude weg.
    if (sip && norm(url.pathname) === sip.path && !loggedOut()) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    if (verdict.action === 'redirect') {
      // Al op de bestemming (bijv. "Alleen berichten" en een tik op Home): niet voor niets herladen.
      if (norm(location.pathname) !== norm(verdict.to)) location.assign(verdict.to);
    } else {
      post({ type: 'blockedClick', path: url.pathname });
    }
  }, true);

  ensureStyle();
  new MutationObserver(function (records) {
    guarded('zoeken', updateSearchCover); // vóór het tekenen, dus geen glimp van het raster
    for (var i = 0; i < records.length; i++) {
      var r = records[i];
      if (r.type === 'characterData') {
        if (hasTextRules) guarded('teksten', checkText, r.target);
        if (ff) guarded('feedfilter', applyFeedFilterIn, r.target);
        continue;
      }
      for (var j = 0; j < r.addedNodes.length; j++) {
        var n = r.addedNodes[j];
        if (n.nodeType === 3) { if (hasTextRules) guarded('teksten', checkText, n); if (ff) guarded('feedfilter', applyFeedFilterIn, n); } else if (n.nodeType === 1) enqueue(n);
      }
    }
    // Eerste echte inhoud: meteen filteren en melden, niet op de volgende ronde wachten.
    if (!readySent && hasContent()) flush(); else schedule();
  }).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
  document.addEventListener('DOMContentLoaded', function () { schedule(); report(); });
  guarded('zoeken', updateSearchCover);
  report();
  scheduleHealth();
  window.__SV_LOADED = true; // tot hier gekomen; Swift controleert dit na elke lading
})();
