import 'order_sound_alert_stub.dart'
    if (dart.library.js_interop) 'order_sound_alert_web.dart' as impl;

/// Hem Web (WebAudio + Browser Notification) hem Mobil (SystemSound + Haptic)
/// için sıfır bağımlılıklı sesli sipariş uyarı köprüsü.
class OrderSoundAlert {
  OrderSoundAlert._();

  static bool _sessionUnlocked = false;
  static bool get isSessionAudioUnlocked => _sessionUnlocked;

  static void unlockAudio() {
    _sessionUnlocked = true;
    impl.unlockAudioImpl();
  }

  static void playNewOrderBell() {
    impl.playAlertSoundImpl('new_order');
  }

  static void playBuyerUpdateChime() {
    impl.playAlertSoundImpl('order_update');
  }

  static Future<String> requestBrowserNotificationPermission() =>
      impl.requestBrowserPermissionImpl();

  static String getBrowserNotificationPermission() =>
      impl.getBrowserPermissionImpl();

  static void showBrowserNotification(String title, String body) =>
      impl.showBrowserNotificationImpl(title, body);
}
