// Haalt de geldende regels bij de app (SafariWebExtensionHandler.swift). Alleen een
// achtergrondscript mag dat. Lukt het niet, dan blijft de laatst bekende stand gelden.
'use strict';
var api = globalThis.browser || globalThis.chrome;

async function sync() {
  var answer;
  try { answer = await api.runtime.sendNativeMessage('application.id', { type: 'config' }); } catch (e) { return { changed: false }; }
  if (!answer || !answer.config) return { changed: false };
  // De tekst zelf vergelijken: opslag mag de volgorde van sleutels veranderen.
  if ((await api.storage.local.get('configTekst')).configTekst === answer.config) return { changed: false };
  await api.storage.local.set({ configTekst: answer.config, config: JSON.parse(answer.config) });
  return { changed: true };
}

api.runtime.onMessage.addListener(function (m, sender, reply) {
  if (!m || m.type !== 'sync') return false;
  sync().then(reply, function () { reply({ changed: false }); });
  return true;
});
