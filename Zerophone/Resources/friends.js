// Zerophone vriendenregel: alleen posts, reels en stories van je vriendenlijst.
// Wordt vóór filter.js geïnjecteerd, in dezelfde afgeschermde JavaScript-wereld. filter.js roept
// dit onderdeel aan; los doet het niets.
//
// De lijst zelf staat in de app (Friends.swift) en komt binnen als `window.__SV_FRIENDS`:
//   { on, self, names: [...], pending: { naam: "vr 1 jan. 10:12" }, sync }
// De scripts van Instagram kunnen die lijst niet lezen, en er gaat niets naar een server.
//
//  a. Feed: een post waarvan de eerste profiellink geen vriend is, wordt verborgen
//  b. Profielen en losse posts: de volgpoort van filter.js vraagt hier of het een vriend is
//  c. Stories: uit de storybalk, en een story die toch opent wordt afgedekt en verlaten
//  d. Meelezen: alleen als de gebruiker daarom vroeg, en alleen op de eigen lijsten Volgers en
//     Volgend, terwijl de gebruiker zelf scrolt. De app scrollt of klikt daar nooit zelf.
//
// Niet op de echte site gecontroleerd: dat de eerste profiellink in een post de maker is, en hoe
// de storybalk en de twee lijsten zijn opgebouwd.
(function () {
  'use strict';

  var NAME = /^[a-z0-9._]{1,30}$/;
  var READ_MS = 400; // wachten tot een nieuwe rij (naam en knop) helemaal staat

  window.__SV_makeFriends = function (o) {
    var cfg = o.cfg;
    var data, names, reserved = new Set(cfg.reservedNames);
    var followTexts = new Set(o.followTexts || []);
    var labels = cfg.storyLabelPatterns.map(function (s) { return new RegExp(s, 'i'); });
    var unknownPosts = new WeakSet();
    var unknown = 0;
    var card = null;
    var coveredPath = null;
    var readTimer = null;
    var readLinks = new WeakMap();
    var sentSelf = null;

    function load(d) {
      data = d || { on: false, names: [] };
      names = new Set(data.names || []);
    }
    load(o.data);

    function clean(raw) {
      var n;
      try { n = decodeURIComponent(raw || '').toLowerCase(); } catch (e) { return null; }
      return NAME.test(n) && !reserved.has(n) ? n : null;
    }

    function allowed(name) { return name === data.self || names.has(name); }

    function linkPath(a) {
      try {
        var u = new URL(a.getAttribute('href'), location.href);
        return u.host === location.host ? u.pathname : null;
      } catch (e) { return null; }
    }

    // "/alice/" -> alice. Met `stories` ook "/stories/alice/..." (profielfoto met een storyring).
    function linkName(a, stories) {
      var p = linkPath(a);
      if (!p) return null;
      var m = p.match(/^\/([^/]+)\/?$/) || (stories && p.match(/^\/stories\/([^/]+)\//));
      return m ? clean(m[1]) : null;
    }

    function firstName(root) {
      var links = root.querySelectorAll('a[href]');
      for (var i = 0; i < links.length; i++) {
        var n = linkName(links[i], true);
        if (n) return n;
      }
      return null;
    }

    // ---------- a. feed ----------

    function show(el) {
      el.removeAttribute('data-sv-friend');
      el.removeAttribute('data-sv-hidden');
      el.style.removeProperty('display');
    }

    function hide(el) {
      el.setAttribute('data-sv-friend', '1');
      el.setAttribute('data-sv-hidden', '1');
      el.style.setProperty('display', 'none', 'important');
      var vids = el.getElementsByTagName('video');
      for (var i = 0; i < vids.length; i++) { try { vids[i].pause(); } catch (e) {} vids[i].muted = true; }
    }

    function judge(el, name) {
      var ours = el.hasAttribute('data-sv-friend');
      if (allowed(name)) { if (ours) show(el); }
      else if (!ours && !el.hasAttribute('data-sv-hidden')) hide(el);
    }

    function checkPost(post) {
      if (post.querySelector(o.postSelector)) return; // bevat meerdere posts
      var name = firstName(post);
      if (name) { judge(post, name); return; }
      // Geen maker te vinden: laten staan (fail-open, net als de volgpoort), wel tellen.
      if (!unknownPosts.has(post)) { unknownPosts.add(post); unknown++; }
    }

    function within(root, sel, fn) {
      var up = root.closest(sel);
      if (up) fn(up);
      var list = root.querySelectorAll(sel);
      for (var i = 0; i < list.length; i++) fn(list[i]);
    }

    // ---------- c. storybalk ----------

    function checkTray(el) {
      if (el.closest(o.postSelector)) return;
      var name = null;
      if (el.tagName === 'A') name = linkName(el, true);
      var label = el.getAttribute('aria-label') || '';
      for (var i = 0; !name && i < labels.length; i++) {
        var m = label.match(labels[i]);
        if (m) name = clean(m[1]);
      }
      if (name) judge(el.closest('li') || el, name);
    }

    function storyName(path) {
      var m = path.match(/^\/stories\/([^/]+)(\/|$)/);
      return m && m[1] !== 'highlights' ? clean(m[1]) : null;
    }

    function pauseAll() {
      var vids = document.getElementsByTagName('video');
      for (var i = 0; i < vids.length; i++) { try { vids[i].pause(); } catch (e) {} vids[i].muted = true; }
    }

    // Snel genoeg voor elke DOM-wijziging: alleen iets doen als het pad is veranderd.
    function checkStory() {
      var path = location.pathname;
      if (path === coveredPath) return;
      var name = data.on ? storyName(path) : null;
      if (!name || allowed(name)) {
        if (coveredPath) { coveredPath = null; o.styleEl('sv-friend-story').textContent = ''; }
        return;
      }
      coveredPath = path;
      o.styleEl('sv-friend-story').textContent = 'body{visibility:hidden!important}';
      pauseAll();
      o.post({ type: 'friendStory' });
    }

    document.addEventListener('play', function () { if (coveredPath) pauseAll(); }, true);

    // ---------- b. profielen en losse posts ----------

    function pageName(path) {
      var m = path.match(/^\/([^/]+)(?:\/(?:reels|tagged))?\/?$/);
      if (!m) m = path.match(/^\/([^/]+)\/(?:p|reel|tv)\/[^/]+/);
      if (m) return clean(m[1]);
      if (!/^\/(p|reel|tv)\//.test(path)) return null;
      var main = document.querySelector('main,[role="main"]');
      return main ? firstName(main) : null;
    }

    // 'friend', 'nofriend' of null (niet te bepalen: dan beslist de volgpoort).
    function relation(path) {
      if (!data.on) return null;
      var name = pageName(path);
      return name ? (allowed(name) ? 'friend' : 'nofriend') : null;
    }

    function showCard(on) {
      var name = on ? pageName(location.pathname) : null;
      if (!name) { if (card) { card.remove(); card = null; } return; }
      var wait = (data.pending || {})[name] || '';
      var key = name + '|' + wait;
      if (card && card.isConnected && card.svKey === key) return;
      if (card) card.remove();
      card = document.createElement('div');
      card.id = 'sv-friend-card';
      card.svKey = key;
      card.setAttribute('role', 'group');
      var text = document.createElement('p');
      text.textContent = wait
        ? name + ' staat klaar. Vanaf ' + wait + ' zie je de posts en stories.'
        : name + ' staat niet op je vriendenlijst. Daarom zie je hier geen posts, reels of stories. Een bericht sturen kan wel.';
      card.appendChild(text);
      if (!wait) {
        var b = document.createElement('button');
        b.type = 'button';
        b.textContent = 'Op vriendenlijst';
        b.addEventListener('click', function (e) {
          e.stopPropagation();
          if (e.isTrusted) o.post({ type: 'friendRequest', name: name });
        });
        card.appendChild(b);
      }
      document.documentElement.appendChild(card);
    }

    // ---------- d. meelezen ----------

    function reportSelf() {
      if (!data.sync && !data.on) return;
      var m = location.pathname.match(/^\/([^/]+)\/?$/);
      var name = m && clean(m[1]);
      if (!name || name === sentSelf || !o.selfSelector || !document.querySelector(o.selfSelector)) return;
      sentSelf = name;
      if (name !== data.self) o.post({ type: 'friendSelf', name: name });
    }

    function ownList() {
      var m = location.pathname.match(/^\/([^/]+)\/(followers|following)\/?$/i);
      return data.sync && data.self && m && clean(m[1]) === data.self ? m[2].toLowerCase() : null;
    }

    // De rij van één persoon: het grootste stuk rond de link zonder een andere naam erin.
    function rowOf(link, name, root) {
      var el = link;
      while (el.parentElement && el.parentElement !== root) {
        var links = el.parentElement.querySelectorAll('a[href]');
        for (var i = 0; i < links.length; i++) {
          var n = linkName(links[i], true);
          if (n && n !== name) return el;
        }
        el = el.parentElement;
      }
      return el;
    }

    // Een Volgen-knop in de rij: een suggestie onder de lijst, niet iemand die je volgt.
    function hasFollowButton(row) {
      var buttons = row.querySelectorAll('button,[role="button"]');
      for (var i = 0; i < buttons.length; i++) if (followTexts.has((buttons[i].textContent || '').trim())) return true;
      return false;
    }

    function readList() {
      readTimer = null;
      var list = ownList();
      if (!list) return;
      var dialogs = document.querySelectorAll('[role="dialog"]');
      var root = dialogs[dialogs.length - 1] || document.querySelector('main,[role="main"]');
      if (!root) return;
      var links = root.querySelectorAll('a[href]');
      var found = new Set();
      for (var i = 0; i < links.length; i++) {
        var name = linkName(links[i], false);
        var key = list + '|' + name;
        if (!name || name === data.self || readLinks.get(links[i]) === key) continue;
        readLinks.set(links[i], key);
        if (list === 'following' && hasFollowButton(rowOf(links[i], name, root))) continue;
        found.add(name);
      }
      if (found.size) o.post({ type: 'friendSeen', list: list, names: Array.from(found) });
    }

    // ---------- voor filter.js ----------

    function scan(root) {
      if (root && root.nodeType === 3) root = root.parentElement;
      if (!root || root.nodeType !== 1) return;
      if (ownList() && !readTimer) readTimer = setTimeout(readList, READ_MS);
      if (!data.on || !o.onFeed()) return;
      within(root, o.postSelector, checkPost);
      within(root, cfg.storyItemSelector, checkTray);
    }

    // Alles terugzetten wat door deze regel verborgen is, en opnieuw beoordelen.
    function setData(d) {
      load(d);
      var ours = document.querySelectorAll('[data-sv-friend]');
      for (var i = 0; i < ours.length; i++) show(ours[i]);
      coveredPath = null;
      o.styleEl('sv-friend-story').textContent = '';
      sentSelf = null;
      route();
      scan(document.body);
    }

    function route() {
      checkStory();
      reportSelf();
    }

    return {
      on: function () { return !!data.on; },
      scan: scan, route: route, checkStory: checkStory, relation: relation, showCard: showCard, setData: setData,
      endAfterHidden: cfg.endAfterHidden, endText: cfg.endText, doneText: cfg.doneText,
      state: function () {
        return { on: !!data.on, names: names.size, unknownPosts: unknown, hidden: document.querySelectorAll('[data-sv-friend]').length, list: ownList() };
      }
    };
  };
})();
