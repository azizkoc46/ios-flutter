import 'dart:js_interop';

@JS('pazarcikUnlockAudio')
external JSBoolean? _jsUnlockAudio();

@JS('pazarcikPlayAlertSound')
external void _jsPlayAlertSound(JSString kind);

@JS('pazarcikRequestBrowserNotif')
external JSPromise<JSString>? _jsRequestBrowserNotif();

@JS('pazarcikGetBrowserNotifPermission')
external JSString? _jsGetBrowserNotifPermission();

@JS('pazarcikShowBrowserNotification')
external void _jsShowBrowserNotification(JSString title, JSString body);

void unlockAudioImpl() {
  try {
    _jsUnlockAudio();
  } catch (_) {}
}

void playAlertSoundImpl(String kind) {
  try {
    _jsPlayAlertSound(kind.toJS);
  } catch (_) {}
}

Future<String> requestBrowserPermissionImpl() async {
  try {
    final promise = _jsRequestBrowserNotif();
    if (promise == null) return 'unsupported';
    final res = await promise.toDart;
    return res.toDart;
  } catch (_) {
    return 'unsupported';
  }
}

String getBrowserPermissionImpl() {
  try {
    return _jsGetBrowserNotifPermission()?.toDart ?? 'default';
  } catch (_) {
    return 'default';
  }
}

void showBrowserNotificationImpl(String title, String body) {
  try {
    _jsShowBrowserNotification(title.toJS, body.toJS);
  } catch (_) {}
}
