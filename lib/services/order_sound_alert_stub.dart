import 'package:flutter/services.dart';

void unlockAudioImpl() {}

void playAlertSoundImpl(String kind) {
  try {
    SystemSound.play(SystemSoundType.alert);
    if (kind == 'new_order') {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
  } catch (_) {}
}

Future<String> requestBrowserPermissionImpl() async => 'granted';

String getBrowserPermissionImpl() => 'granted';

void showBrowserNotificationImpl(String title, String body) {}
