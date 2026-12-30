'use strict';
var api = globalThis.browser || globalThis.chrome;
api.storage.local.get('teller').then(function (r) {
  var d = new Date();
  var key = d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2);
  document.getElementById('vandaag').textContent = (r.teller || {})[key] || 0;
});
