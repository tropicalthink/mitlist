// The way out of offline_worker.js (docs/release-runbook.md): the browser
// takes this worker on the next visit, whatever the one before did, and all
// that was saved of the app goes. Notifications go on; nothing else is between
// the app and the server.
(function () {
  'use strict';

  const drop = event => event.waitUntil(caches.keys().then(names =>
    Promise.all(names
      .filter(name => name.startsWith('mitlist-app-'))
      .map(name => caches.delete(name)))));

  self.addEventListener('install', () => self.skipWaiting());
  self.addEventListener('activate', drop);
  // The app asks once a visit to be saved: what the last time missed goes then.
  self.addEventListener('message', event => {
    if (event.data && event.data.mitlistSave) drop(event);
  });
})();
