/* eslint-disable no-undef */
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyCtpHn1bsvLL0qa5yINP2Iqs63_cFcvGXo',
  appId: '1:615903758381:web:45f43002331febe9b610a4',
  messagingSenderId: '615903758381',
  projectId: 'pazarcik-portal-7faf2',
  authDomain: 'pazarcik-portal-7faf2.firebaseapp.com',
  storageBucket: 'pazarcik-portal-7faf2.firebasestorage.app',
  measurementId: 'G-QSL6V7W48R',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(function(payload) {
  const notif = payload.notification || {};
  const data = payload.data || {};
  const title = notif.title || data.title || 'Pazarcık Portal';
  const options = {
    body: notif.body || data.body || '',
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    data: data,
  };
  self.registration.showNotification(title, options);
});

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  const data = (event.notification && event.notification.data) || {};
  const targetUrl = data.linkUrl || data.url || '/';
  event.waitUntil(
    clients.matchAll({type: 'window', includeUncontrolled: true}).then(function(windowClients) {
      for (let i = 0; i < windowClients.length; i++) {
        const client = windowClients[i];
        if ('focus' in client) {
          return client.focus();
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(targetUrl);
      }
    }),
  );
});
