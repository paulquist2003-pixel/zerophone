// Zerophone in Safari: doet wat in de app WebViewStore.swift doet, voor zover een extensie dat kan.
// Volgorde in het manifest: regels.js (strengste stand), filter-los.js (filter.js, nog niet gestart),
// en dan dit bestand. Draait net als in de app in een eigen, afgeschermde JavaScript-wereld.
(function () {
  'use strict';
  var api = globalThis.browser || globalThis.chrome;
  var STORAGE_WAIT_MS = 500;   // daarna beginnen met de strengste stand
  var ROUTE_POLL_MS = 250;
  var SYNC_MS = 60000;
  var SWIPE_TEXT = 'Eén video bekijken mag, doorswipen niet';

  var cfg = null;
  var lastHandled = null;
  var lastPath = '/';
  var lastWasSingle = false;
  var seenPath = null;

  // Tot de instellingen gelezen zijn en het filter draait, is er niets te zien.
  var cover = document.createElement('style');
  cover.textContent = 'html{visibility:hidden!important}';
  document.documentElement.appendChild(cover);

  function norm(path) {
    var p = (path || '/').toLowerCase();
    return p.charAt(p.length - 1) === '/' ? p : p + '/';
  }

  // Zelfde volgorde als PlatformRules in Swift en classify() in filter.js.
  function verdict(path) {
    var p = norm(path);
    var starts = function (s) { return p.indexOf(s) === 0; };
    if (cfg.redirects[p]) return { to: cfg.redirects[p] };
    if (cfg.allowedPathPrefixes.some(starts)) return {};
    if (cfg.blockedExactPaths.indexOf(p) >= 0 || cfg.blockedPathPrefixes.some(starts)) return { blocked: true };
    return {};
  }

  // Waar je heen gaat als er niets is om naar terug te gaan.
  function startPath() { return cfg.redirects['/'] || '/'; }

  function blockText(path) {
    var p = norm(path);
    if (p.indexOf('/stories/') === 0) return 'Stories staan uit';
    if (p.indexOf('/reels/') === 0) return 'Reels staan uit';
    if (p.indexOf('/explore/') === 0) return 'Verkennen staat uit';
    return 'Reels en Verkennen staan uit';
  }

  // ---------- melding en teller ----------

  var banner = null;
  var bannerTimer = null;
  function showBanner(text) {
    if (!banner) {
      banner = document.createElement('div');
      banner.setAttribute('role', 'status');
      banner.style.cssText = 'position:fixed;left:16px;right:16px;top:calc(12px + env(safe-area-inset-top));' +
        'z-index:2147483647;padding:14px 16px;border-radius:14px;text-align:center;pointer-events:none;' +
        'font:600 15px/1.35 -apple-system,system-ui,sans-serif;background:#111;color:#fff';
      banner.id = 'zp-melding';
    }
    banner.textContent = text;
    document.documentElement.appendChild(banner);
    clearTimeout(bannerTimer);
    bannerTimer = setTimeout(function () { banner.remove(); }, 4000);
  }

  function day() {
    var d = new Date();
    return d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2);
  }

  var lastCount = 0;
  function count() {
    if (Date.now() - lastCount < 1500) return Promise.resolve(); // zelfde gebeurtenis via twee wegen
    lastCount = Date.now();
    return api.storage.local.get('teller').then(function (r) {
      var t = r.teller || {};
      t[day()] = (t[day()] || 0) + 1;
      return api.storage.local.set({ teller: t });
    }).catch(function () {});
  }

  // Na een nieuwe lading alsnog vertellen waarom je hier bent.
  function leaveNote(text) { try { sessionStorage.setItem('zp-melding', text); } catch (e) {} }
  function takeNote() {
    try {
      var t = sessionStorage.getItem('zp-melding');
      if (t) { sessionStorage.removeItem('zp-melding'); showBanner(t); }
    } catch (e) {}
  }

  // ---------- routes ----------

  function block(text) {
    count();
    // De site wisselde zelf van pagina, dus er is altijd een vorige.
    history.back();
    showBanner(text);
  }

  function handleRoute(path) {
    var p = norm(path);
    if (p === lastHandled) return;
    lastHandled = p;
    if (cfg.searchInPlace && cfg.searchInPlace.path === p) { lastPath = path; lastWasSingle = false; return; }
    var v = verdict(path);
    if (v.to) { location.replace(v.to); return; }
    if (v.blocked) { block(blockText(path)); return; }
    var single = !!cfg.singleViewPathPattern && new RegExp(cfg.singleViewPathPattern).test(path);
    if (single && lastWasSingle && p !== norm(lastPath)) { block(SWIPE_TEXT); return; }
    lastPath = path;
    lastWasSingle = single;
  }

  // pushState van de site is vanuit deze wereld niet te onderscheppen en Safari geeft er geen
  // melding van. Daarom kijken bij elke wijziging van de pagina, en als vangnet vier keer per seconde.
  function checkRoute() {
    if (location.pathname === seenPath) return;
    seenPath = location.pathname;
    handleRoute(seenPath);
    if (window.__SV_route) window.__SV_route();
  }

  function onFilterMessage(m) {
    if (m.type === 'blockedClick') { count(); showBanner(blockText(m.path)); }
    else if (m.type === 'swipeBlocked') { if (m.leave) block(SWIPE_TEXT); else { count(); showBanner(SWIPE_TEXT); } }
    else if (m.type === 'feedEnd') count();
    else if (m.type === 'searchFallback') location.replace(cfg.redirects[cfg.searchInPlace.path] || '/');
  }

  // ---------- instellingen uit de app ----------

  // De app rekent uit wat nu geldt (schakelaars, bedenktijd, tijdelijk open). Hier alleen ophalen.
  function sync() {
    if (document.hidden) return;
    Promise.resolve(api.runtime.sendMessage({ type: 'sync' })).then(function (r) {
      // In een chat niet herladen: dan ben je kwijt wat je typte. De volgende lading pakt het op.
      if (r && r.changed && norm(location.pathname).indexOf('/direct/') !== 0) location.reload();
    }).catch(function () {});
  }

  function begin(stored) {
    if (cfg) return;
    cfg = stored || globalThis.__ZP_RULES;
    var first = verdict(location.pathname);
    if (first.to || first.blocked) {
      // De bedekking blijft staan. Eerst tellen: een nieuwe lading breekt het opslaan anders af.
      var go = function () { location.replace(first.to || startPath()); };
      if (!first.blocked) { go(); return; }
      leaveNote(blockText(location.pathname));
      Promise.race([count(), new Promise(function (r) { setTimeout(r, 300); })]).then(go);
      return;
    }
    window.__SV_CONFIG = cfg;
    window.__SV_ENV = { lockZoom: true, otherHosts: [] };
    // filter.js stuurt berichten zoals in de app; hier komen ze bij dit bestand uit.
    Object.defineProperty(window, 'webkit', {
      configurable: true,
      value: { messageHandlers: { sv: { postMessage: onFilterMessage } } }
    });
    seenPath = location.pathname;
    handleRoute(seenPath);
    globalThis.__ZP_FILTER();
    cover.remove();
    takeNote();
    new MutationObserver(checkRoute).observe(document.documentElement, { childList: true, subtree: true });
    window.addEventListener('popstate', checkRoute);
    setInterval(checkRoute, ROUTE_POLL_MS);
    sync();
    document.addEventListener('visibilitychange', sync);
    setInterval(sync, SYNC_MS);
  }

  setTimeout(begin, STORAGE_WAIT_MS);
  api.storage.local.get('config').then(function (r) { begin(r.config); }, function () { begin(); });
})();
