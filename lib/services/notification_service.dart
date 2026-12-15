import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart' as perm_handler;
import 'package:pazarcik_portal/services/notification_router.dart';
import 'package:pazarcik_portal/services/order_sound_alert.dart';
import 'package:pazarcik_portal/widgets/interactive_poll_dialog.dart';
import 'package:pazarcik_portal/widgets/cek_gonder_reply_dialog.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  GlobalKey<NavigatorState>? navigatorKey;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot>? _buyerOrderSub;
  final Map<String, String> _knownBuyerOrderStatuses = {};
  bool _buyerOrdersInitialized = false;
  bool _isInitialized = false;
  AuthorizationStatus _lastAuthStatus = AuthorizationStatus.notDetermined;

  final ValueNotifier<bool> permissionGrantedNotifier = ValueNotifier<bool>(true);

  bool get isPermissionGranted => permissionGrantedNotifier.value;
  AuthorizationStatus get lastAuthorizationStatus => _lastAuthStatus;

  Future<void> _safeSubscribeTopic(String topic) async {
    if (kIsWeb) return;
    try {
      await FirebaseMessaging.instance.subscribeToTopic(topic);
    } catch (e) {
      debugPrint('Topic abonelik uyarısı ($topic): $e');
    }
  }

  Future<void> _safeUnsubscribeTopic(String topic) async {
    if (kIsWeb) return;
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
    } catch (e) {
      debugPrint('Topic çıkış uyarısı ($topic): $e');
    }
  }

  // --- KANALLAR ---
  // 🔥 Genel bildirimler
  static const AndroidNotificationChannel mainChannel =
      AndroidNotificationChannel(
    'pazarcik_main_channel_v5',
    'Genel Bildirimler',
    description: 'Haber, duyuru ve genel mesajlar.',
    importance: Importance.max,
    playSound: true,
  );

  // 🔥 ESNAF SİPARİŞ KANALI (v5 OLARAK TERTEMİZ BAŞLIYOR)
  static const AndroidNotificationChannel sellerOrderChannel =
      AndroidNotificationChannel(
    'seller_order_channel_v5',
    'Mağaza Sipariş Uyarıları',
    description: 'Yeni sipariş geldiğinde çalan kanal.',
    importance: Importance.max, // En yüksek öncelik
    playSound: true,
    enableVibration: true,
  );

  static const AndroidNotificationChannel customerOrderChannel =
      AndroidNotificationChannel(
    'customer_order_channel_v5',
    'Sipariş Durum Güncellemeleri',
    importance: Importance.max,
    playSound: true,
  );

  static const AndroidNotificationChannel namazChannel =
      AndroidNotificationChannel(
    'namaz_vakti_channel_v4',
    'Namaz Vakti Hatırlatıcı',
    importance: Importance.max,
    playSound: true,
  );

  static const AndroidNotificationChannel earthquakeChannel =
      AndroidNotificationChannel(
    'earthquake_alert_channel_v1',
    'Deprem Bilgilendirmeleri',
    description: 'Bölgesel deprem bilgilendirme bildirimleri.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static const AndroidNotificationChannel jobChannel =
      AndroidNotificationChannel(
    'job_alerts_channel_v1',
    'İş İlanları Bildirimleri',
    description: 'Pazarcık yeni iş ve kariyer ilanları bildirimleri.',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  Future<void> initialize(GlobalKey<NavigatorState> key, {bool requestSystemPromptImmediately = false}) async {
    navigatorKey = key;
    if (_isInitialized) {
      await refreshPermissionAndSyncToken();
      return;
    }
    _isInitialized = true;

    if (!kIsWeb) {
      tz.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    }

    // 1. Mevcut Bildirim İznini Kontrol Et (Girişte özel bildirim karşılama ekranı göstermek için)
    await refreshPermissionStatusOnly();
    if (requestSystemPromptImmediately) {
      await requestAndActivateNotifications();
    }

    // 2. Foreground Ayarları (Uygulama açıkken tepeden sesli düşmesi için)
    if (!kIsWeb) {
      try {
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}

      // 3. Android Kanallarını Sisteme Kaydet
      final androidPlugin =
          _localNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(mainChannel);
      await androidPlugin?.createNotificationChannel(sellerOrderChannel);
      await androidPlugin?.createNotificationChannel(customerOrderChannel);
      await androidPlugin?.createNotificationChannel(namazChannel);
      await androidPlugin?.createNotificationChannel(earthquakeChannel);
      await androidPlugin?.createNotificationChannel(jobChannel);

      // 4. Local Notifications Başlatma
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: DarwinInitializationSettings(),
      );

      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (details) =>
            _handleNotificationClick(details.payload),
      );
    }

    // 5. Token İşlemleri & Oturum Dinleyici (Alıcıya otomatik sesli sipariş bildirimi!)
    _saveToken();
    try {
      FirebaseMessaging.instance.onTokenRefresh.listen(_updateTokenInFirestore);
    } catch (_) {}
    _authSub?.cancel();
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null && !user.isAnonymous) {
        _saveToken();
        // Profil yeni oluşturuluyorsa 2.5 sn sonra tekrar eşitle (race condition koruması)
        Future.delayed(const Duration(milliseconds: 2500), () {
          final cur = FirebaseAuth.instance.currentUser;
          if (cur != null && !cur.isAnonymous) {
            _saveToken();
          }
        });
        _startBuyerOrderWatcher(user.uid);
      } else {
        _buyerOrderSub?.cancel();
        _knownBuyerOrderStatuses.clear();
        _buyerOrdersInitialized = false;
      }
    });
    final current = FirebaseAuth.instance.currentUser;
    if (current != null && !current.isAnonymous) {
      _startBuyerOrderWatcher(current.uid);
    }

    await _safeSubscribeTopic("all_users");
    await _safeSubscribeTopic("pazarcik_duyuru");

    // 5b. Deprem bildirimleri (varsayılan: açık)
    final prefs = await SharedPreferences.getInstance();
    final earthquakeEnabled = prefs.getBool('earthquake_bildirim') ?? true;
    if (earthquakeEnabled) {
      await _safeSubscribeTopic('earthquake_alerts');
    } else {
      await _safeUnsubscribeTopic('earthquake_alerts');
    }

    // 5c. İş İlanları bildirimleri (varsayılan: pasif)
    final jobNotifEnabled =
        prefs.getBool('is_job_notifications_enabled') ?? false;
    if (jobNotifEnabled) {
      await _safeSubscribeTopic('is_ilanlari');
    } else {
      await _safeUnsubscribeTopic('is_ilanlari');
    }

    // 6. Dinleyiciler (Web dahil HER platformda aktif!)
    FirebaseMessaging.onMessage.listen(_showNotification);
    FirebaseMessaging.onMessageOpenedApp
        .listen((msg) => _handleNotificationClick(jsonEncode(msg.data)));

    // 7. Kapalıyken Tıklanma
    try {
      RemoteMessage? initialMessage =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        Future.delayed(const Duration(seconds: 1),
            () => _handleNotificationClick(jsonEncode(initialMessage.data)));
      }
    } catch (_) {}
  }

  /// Alıcıya (müşteriye) sipariş durumu değiştiğinde ANINDA otomatik sesli bildirim & uyarı verir.
  void _startBuyerOrderWatcher(String uid) {
    _buyerOrderSub?.cancel();
    _knownBuyerOrderStatuses.clear();
    _buyerOrdersInitialized = false;

    _buyerOrderSub = FirebaseFirestore.instance
        .collection('orders')
        .where('customerId', isEqualTo: uid)
        .limit(25)
        .snapshots()
        .listen((snap) {
      if (!_buyerOrdersInitialized) {
        for (final doc in snap.docs) {
          final st = (doc.data()['status'] ?? '').toString();
          _knownBuyerOrderStatuses[doc.id] = st;
        }
        _buyerOrdersInitialized = true;
        return;
      }

      for (final change in snap.docChanges) {
        if (change.type != DocumentChangeType.modified) continue;
        final data = change.doc.data();
        if (data == null) continue;
        final newStatus = (data['status'] ?? '').toString();
        final oldStatus = _knownBuyerOrderStatuses[change.doc.id];
        _knownBuyerOrderStatuses[change.doc.id] = newStatus;
        if (oldStatus == null || oldStatus == newStatus || newStatus.isEmpty) {
          continue;
        }

        final storeName = (data['storeName'] ??
                data['restaurantName'] ??
                'Pazarcık Esnafı')
            .toString();
        final title = _buyerStatusTitle(newStatus);
        final body = '$storeName: ${_buyerStatusBody(newStatus)}';

        // 1. Sesli uyarı çal (Web + Mobil)
        OrderSoundAlert.playBuyerUpdateChime();

        // 2. Web'de masaüstü/tarayıcı bildirimi, Mobilde sesli yerel bildirim
        if (kIsWeb) {
          OrderSoundAlert.showBrowserNotification(title, body);
        } else {
          showOrderAlertLocal(
            title: title,
            body: body,
            isSellerOrder: false,
            payload: jsonEncode({
              'type': 'order_status',
              'orderId': change.doc.id,
              'status': newStatus,
            }),
          );
        }

        // 3. Ekranda canlı üst snackbar uyarısı göster
        final ctx = navigatorKey?.currentContext;
        if (ctx != null && ctx.mounted) {
          ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(CupertinoIcons.bell_fill,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 13)),
                        Text(body, style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF059669),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          );
        }
      }
    }, onError: (e) {
      debugPrint('Alıcı sipariş dinleyici uyarısı: $e');
    });
  }

  String _buyerStatusTitle(String status) {
    switch (status) {
      case 'Sipariş Onaylandı':
        return '✅ Siparişiniz Onaylandı!';
      case 'Hazırlanıyor':
        return '👨‍🍳 Siparişiniz Hazırlanıyor!';
      case 'Yolda':
        return '🛵 Kurye Yola Çıktı!';
      case 'Kapıda':
        return '🔔 Kuryeniz Kapıda!';
      case 'Teslim Edildi':
        return '🎉 Siparişiniz Teslim Edildi!';
      case 'İptal Edildi':
        return '❌ Sipariş İptal Edildi';
      default:
        return '🔔 Sipariş Durumu Güncellendi';
    }
  }

  String _buyerStatusBody(String status) {
    switch (status) {
      case 'Sipariş Onaylandı':
        return 'Siparişiniz onaylandı ve hemen hazırlanmaya başlanıyor.';
      case 'Hazırlanıyor':
        return 'Ürünleriniz özenle hazırlanıyor.';
      case 'Yolda':
        return 'Siparişiniz kuryeye teslim edildi, kapınıza geliyor.';
      case 'Kapıda':
        return 'Kuryeniz adresinize ulaştı, lütfen teslim alınız.';
      case 'Teslim Edildi':
        return 'Siparişiniz teslim edildi. İyi günlerde kullanın!';
      case 'İptal Edildi':
        return 'Siparişiniz iptal edildi.';
      default:
        return 'Güncel durum: $status';
    }
  }

  /// Hem satıcı hem alıcı için anında sesli yerel bildirim gösterir.
  Future<void> showOrderAlertLocal({
    required String title,
    required String body,
    required bool isSellerOrder,
    String? payload,
  }) async {
    if (kIsWeb) {
      OrderSoundAlert.showBrowserNotification(title, body);
      return;
    }
    try {
      final ch = isSellerOrder ? sellerOrderChannel : customerOrderChannel;
      await _localNotifications.show(
        DateTime.now().millisecondsSinceEpoch % 100000,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            ch.id,
            ch.name,
            channelDescription: ch.description,
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            enableVibration: true,
            icon: '@mipmap/ic_launcher',
            color: isSellerOrder
                ? const Color(0xFFFF6B00)
                : const Color(0xFF059669),
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            presentBadge: true,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('Yerel bildirim gösterim hatası: $e');
    }
  }

  // --- UYGULAMA AÇIKKEN (FOREGROUND) BİLDİRİM GÖSTERİMİ ---
  void _showNotification(RemoteMessage message) async {
    final notification = message.notification;
    final data = message.data;
    if (notification == null && data.isEmpty) return;

    String type = data['type'] ?? 'default';
    AndroidNotificationChannel targetChannel = mainChannel;

    if (type == 'new_order' || type == 'order' || type == 'market_order') {
      targetChannel = sellerOrderChannel;
      OrderSoundAlert.playNewOrderBell();
      debugPrint("Esnafa yeni sipariş bildirimi tetiklendi.");
    } else if (type == 'order_status' || type == 'order_update') {
      targetChannel = customerOrderChannel;
      OrderSoundAlert.playBuyerUpdateChime();
    } else if (type == 'namaz') {
      targetChannel = namazChannel;
    } else if (type == 'earthquake') {
      targetChannel = earthquakeChannel;
    } else if (type == 'job' || type == 'job_posting' || type == 'is_ilani') {
      targetChannel = jobChannel;
    }

    if (kIsWeb) {
      OrderSoundAlert.showBrowserNotification(
        notification?.title ?? data['title']?.toString() ?? 'Pazarcık Portal',
        notification?.body ?? data['body']?.toString() ?? '',
      );
      return;
    }

    BigPictureStyleInformation? bigPictureStyle;
    if (data['image'] != null && data['image'].toString().isNotEmpty) {
      try {
        final String imagePath = await _downloadAndSaveFile(
            data['image'], 'img_${DateTime.now().millisecond}.jpg');
        bigPictureStyle = BigPictureStyleInformation(
          FilePathAndroidBitmap(imagePath),
          contentTitle: notification?.title ?? data['title'],
          summaryText: notification?.body ?? data['body'],
        );
      } catch (e) {
        debugPrint("Resim hatası: $e");
      }
    }

    _localNotifications.show(
      DateTime.now().millisecond,
      notification?.title ?? data['title'],
      notification?.body ?? data['body'],
      NotificationDetails(
        android: AndroidNotificationDetails(
          targetChannel.id,
          targetChannel.name,
          channelDescription: targetChannel.description,
          importance: Importance.max, // ZORUNLU: Açılır pencere için
          priority: Priority.max, // ZORUNLU: Açılır pencere için
          styleInformation: bigPictureStyle,
          icon: '@mipmap/ic_launcher',
          color: const Color(0xFF0056D2),
          playSound: true,
          enableVibration: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentSound: true,
          presentAlert: true,
          presentBadge: true,
        ),
      ),
      payload: jsonEncode(data),
    );
  }

// --- TIKLAMA YÖNETİMİ ---
  Future<void> _handleNotificationClick(String? payload) async {
    if (payload == null) return;
    Map<String, dynamic> data = {};
    try {
      data = Map<String, dynamic>.from(jsonDecode(payload));
    } catch (e) {
      debugPrint("Payload parse hatası: $e");
      return;
    }

    final notificationId = (data['notificationId'] ?? '').toString();
    if (notificationId.isNotEmpty) {
      await markAppNotificationAsRead(notificationId, source: 'push_click');
    }

    final personalNotifId =
        (data['personalNotifId'] ?? data['inAppNotifId'] ?? '').toString();
    if (personalNotifId.isNotEmpty) {
      await markPersonalNotificationAsRead(personalNotifId);
    }

    if (navigatorKey?.currentContext == null &&
        navigatorKey?.currentState == null) {
      return;
    }
    final context =
        navigatorKey!.currentContext ?? navigatorKey!.currentState!.context;

    final type = data['type'] ?? '';
    if (type == 'cek_gonder_reply' || data['targetType'] == 'cek_gonder') {
      CekGonderReplyDialog.show(context,
          data: data, docId: (data['docId'] ?? data['targetId'])?.toString());
      return;
    } else if (type == 'complaint_reply') {
      showSimpleDetail(
          data['title'] ?? "Yanıt", data['message'] ?? "Mesajınız var.");
      return;
    } else if (type == 'poll') {
      _showPollDialog(
          data['question'] ?? "Anket",
          List<String>.from(jsonDecode(data['options'] ?? '[]')),
          data['pollId'] ?? "0");
      return;
    }

    await NotificationRouter.navigateToTarget(context, data);
  }

  Future<void> markAppNotificationAsRead(
    String notificationId, {
    String source = 'inbox',
  }) async {
    if (notificationId.trim().isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return;

    String resolvedName = (user.displayName ?? '').trim();
    String resolvedEmail = (user.email ?? '').trim();
    String resolvedPhone = (user.phoneNumber ?? '').trim();

    try {
      final customerSnap = await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .get();
      if (customerSnap.exists) {
        final d = customerSnap.data() ?? {};
        if (resolvedName.isEmpty) {
          resolvedName = (d['fullName'] ?? d['fullname'] ?? d['name'] ?? '')
              .toString()
              .trim();
        }
        if (resolvedEmail.isEmpty) {
          resolvedEmail = (d['email'] ?? '').toString().trim();
        }
        if (resolvedPhone.isEmpty) {
          resolvedPhone =
              (d['phone'] ?? d['phoneNumber'] ?? '').toString().trim();
        }
      }
    } catch (_) {}

    if (resolvedName.isEmpty) {
      resolvedName = resolvedEmail.isNotEmpty ? resolvedEmail : 'Pazarcık Üyesi';
    }

    try {
      await FirebaseFirestore.instance
          .collection('app_notifications')
          .doc(notificationId)
          .collection('reads')
          .doc(user.uid)
          .set({
        'uid': user.uid,
        'userName': resolvedName,
        'userEmail': resolvedEmail,
        'userPhone': resolvedPhone,
        'platform': kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        'source': source,
        'readAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Okundu kaydı yazma uyarısı ($notificationId): $e');
    }
  }

  Future<void> markPersonalNotificationAsRead(String docId) async {
    if (docId.trim().isEmpty) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return;
    try {
      await FirebaseFirestore.instance
          .collection('notifications')
          .doc(docId)
          .update({
        'isRead': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  // --- İZİN DURUMU KONTROL & GİRİŞTE AKTİFLEŞTİRME ---
  Future<bool> refreshPermissionStatusOnly() async {
    try {
      if (kIsWeb) {
        final perm = OrderSoundAlert.getBrowserNotificationPermission();
        final granted = perm == 'granted';
        _lastAuthStatus = granted
            ? AuthorizationStatus.authorized
            : (perm == 'denied'
                ? AuthorizationStatus.denied
                : AuthorizationStatus.notDetermined);
        permissionGrantedNotifier.value = granted;
        return granted;
      }

      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      _lastAuthStatus = settings.authorizationStatus;
      bool granted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;

      // Android 13+ ekstra çalışma zamanı izin kontrolü
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final status = await perm_handler.Permission.notification.status;
          if (status.isDenied || status.isPermanentlyDenied) {
            granted = false;
            _lastAuthStatus = AuthorizationStatus.denied;
          } else if (status.isGranted) {
            granted = true;
            _lastAuthStatus = AuthorizationStatus.authorized;
          }
        } catch (_) {}
      }

      permissionGrantedNotifier.value = granted;
      return granted;
    } catch (e) {
      debugPrint('Bildirim izin kontrol uyarısı: $e');
      return permissionGrantedNotifier.value;
    }
  }

  Future<bool> refreshPermissionAndSyncToken() async {
    final granted = await refreshPermissionStatusOnly();
    await _syncPermissionStateToCustomerDoc(granted);
    if (granted) {
      await _saveToken();
      await _safeSubscribeTopic("all_users");
      await _safeSubscribeTopic("pazarcik_duyuru");
    }
    return granted;
  }

  /// Kullanıcının girişte tek dokunuşla bildirimleri aktif etmesini sağlar.
  /// İzin sistem tarafından daha önce kalıcı reddedilmişse ve [openSettingsIfPermanentlyDenied]
  /// true ise doğrudan telefonun uygulama bildirim ayarlarını açar.
  Future<bool> requestAndActivateNotifications({
    bool openSettingsIfPermanentlyDenied = false,
  }) async {
    try {
      OrderSoundAlert.unlockAudio();

      if (kIsWeb) {
        final browserPerm =
            await OrderSoundAlert.requestBrowserNotificationPermission();
        try {
          await FirebaseMessaging.instance.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );
        } catch (_) {}
        final granted = browserPerm == 'granted' ||
            OrderSoundAlert.getBrowserNotificationPermission() == 'granted';
        _lastAuthStatus = granted
            ? AuthorizationStatus.authorized
            : AuthorizationStatus.denied;
        permissionGrantedNotifier.value = granted;
        await _syncPermissionStateToCustomerDoc(granted);
        if (granted) {
          await _saveToken();
        }
        return granted;
      }

      // Android 13+ çalışma zamanı izni
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final preStatus = await perm_handler.Permission.notification.status;
          final reqStatus =
              await perm_handler.Permission.notification.request();
          if ((reqStatus.isPermanentlyDenied ||
                  (preStatus.isDenied && reqStatus.isDenied)) &&
              openSettingsIfPermanentlyDenied) {
            await perm_handler.openAppSettings();
          }
        } catch (_) {}
      }

      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      _lastAuthStatus = settings.authorizationStatus;

      bool granted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;

      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final st = await perm_handler.Permission.notification.status;
          granted = st.isGranted;
        } catch (_) {}
      }

      if (!granted &&
          openSettingsIfPermanentlyDenied &&
          defaultTargetPlatform == TargetPlatform.iOS) {
        await perm_handler.openAppSettings();
      }

      permissionGrantedNotifier.value = granted;
      await _syncPermissionStateToCustomerDoc(granted);

      if (granted) {
        await _safeSubscribeTopic("all_users");
        await _safeSubscribeTopic("pazarcik_duyuru");
        await _saveToken();
      }
      return granted;
    } catch (e) {
      debugPrint('Bildirim aktifleştirme hatası: $e');
      return false;
    }
  }

  Future<void> _syncPermissionStateToCustomerDoc(bool granted) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return;
    try {
      final docRef =
          FirebaseFirestore.instance.collection('customers').doc(user.uid);
      final snap = await docRef.get();
      if (!snap.exists) return;
      await docRef.set({
        'notificationsEnabled': granted,
        'notifPermissionStatus': granted ? 'granted' : 'denied',
        'notifPlatform': kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        'lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  // --- ANKET DİYALOGU ---
  void _showPollDialog(String question, List<String> options, String pollId) {
    if (navigatorKey?.currentContext == null) return;
    InteractivePollDialog.show(
      navigatorKey!.currentContext!,
      question: question,
      options: options,
      pollId: pollId,
    );
  }

  // --- TOPIC / HABER ABONELİK ---
  Future<void> updateSubscription(String kategori, String secilenSiklik) async {
    final tumTopicler = [
      "gundem_aninda",
      "gundem_saatlik",
      "gundem_gunluk",
      "maras_aninda",
      "maras_saatlik",
      "maras_gunluk",
      "pazarcik_aninda",
      "pazarcik_saatlik",
      "pazarcik_gunluk"
    ];

    for (var topic in tumTopicler) {
      if (topic.startsWith(kategori)) {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      }
    }

    if (secilenSiklik.isNotEmpty) {
      String yeniTopic = kategori + secilenSiklik;
      await FirebaseMessaging.instance.subscribeToTopic(yeniTopic);
      debugPrint("Yeni Abonelik: $yeniTopic");
    }
  }

  // --- TOKEN YÖNETİMİ ---
  Future<void> _saveToken() async {
    try {
      if (kIsWeb) {
        // Web'de henüz bildirim izni verilmemişse tarayıcı izin popup'ını zamansız tetiklememek için bekle
        if (OrderSoundAlert.getBrowserNotificationPermission() != 'granted') {
          return;
        }
      } else {
        // iOS'ta APNs token'ın sisteme oturması 1-2 saniye sürebilir; hazır değilse kısa bekleme yap
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          for (int i = 0; i < 4; i++) {
            final apns = await FirebaseMessaging.instance.getAPNSToken();
            if (apns != null && apns.isNotEmpty) break;
            await Future.delayed(const Duration(milliseconds: 700));
          }
        }
      }
      String? token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _updateTokenInFirestore(token);
      }
    } catch (e) {
      debugPrint("FCM token alma hatası: $e");
    }
  }

  Future<void> _updateTokenInFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // KRITIK DUZELTME:
    // _ensureGuestSession() (main.dart) uygulama acilisinda otomatik
    // olarak anonim bir oturum aciyor. Bu fonksiyon o anonim kullanici
    // icin de tetikleniyordu ve customers/{uid} dokumani henuz mevcut
    // olmadigindan set(merge:true) cagrisi Firestore tarafindan bir
    // "create" islemi olarak degerlendiriliyordu. Guvenlik kurallarindaki
    // create sarti ise 'role' alaninin string olmasini istiyor (admin
    // olamayacak sekilde), ama burada sadece fcmToken/lastActive
    // gonderiliyordu. Sonuc: PERMISSION_DENIED, ve bu hata yakalanmadigi
    // icin uygulama acilisi tamamen patliyordu.
    // Anonim kullanicinin zaten kendi customers belgesi olmayacagi icin
    // (gercek hesaba gecince zaten yeni token kaydedilecek) bu kullanici
    // turunde islemi tamamen atliyoruz.
    if (user.isAnonymous) {
      debugPrint("Anonim kullanıcı için FCM token kaydı atlandı.");
      return;
    }

    try {
      await _safeSubscribeTopic("customer_${user.uid}");

      final userDoc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .get();

      if (!userDoc.exists) {
        debugPrint(
            "customers/${user.uid} henüz oluşmamış, 2 sn sonra tekrar denenecek.");
        Future.delayed(const Duration(seconds: 2), () async {
          try {
            final retrySnap = await FirebaseFirestore.instance
                .collection('customers')
                .doc(user.uid)
                .get();
            if (retrySnap.exists) {
              await _updateTokenInFirestore(token);
            }
          } catch (_) {}
        });
        return;
      }

      final granted = await refreshPermissionStatusOnly();
      final role = (userDoc.data()?['role'] ?? '').toString();
      if (role == 'satici' || role == 'seller' || role == 'kurumsal_satici') {
        await _safeSubscribeTopic("seller_${user.uid}");
        await FirebaseFirestore.instance
            .collection('sellers')
            .doc(user.uid)
            .set({
          'sellerNotificationEnabled': true,
          'fcmToken': token,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .set({
        'fcmToken': token,
        'notificationsEnabled': granted,
        'notifPermissionStatus': granted ? 'granted' : 'denied',
        'notifPlatform': kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        'tokenUpdatedAt': FieldValue.serverTimestamp(),
        'lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint("FCM token Firestore güncelleme hatası: $e");
    }
  }

  // --- ESNAF / MARKET BİLDİRİMİNİ KALICI OLARAK AÇ ---
  Future<bool> subscribeAsSeller(String sellerId, {String? marketId}) async {
    try {
      OrderSoundAlert.unlockAudio();

      if (kIsWeb) {
        await OrderSoundAlert.requestBrowserNotificationPermission();
      } else {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        if (settings.authorizationStatus == AuthorizationStatus.denied) {
          return false;
        }
      }

      await _safeSubscribeTopic("seller_$sellerId");

      String? token;
      try {
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}

      await FirebaseFirestore.instance.collection('sellers').doc(sellerId).set({
        'sellerNotificationEnabled': true,
        if (token != null && token.isNotEmpty) 'fcmToken': token,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (token != null && token.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('customers')
              .doc(sellerId)
              .set({
            'fcmToken': token,
            'lastActive': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }

      if (marketId != null && marketId.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('markets')
              .doc(marketId)
              .set({
            'sellerNotificationEnabled': true,
            if (token != null && token.isNotEmpty) 'fcmToken': token,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }

      debugPrint(
          "🚀 Esnaf/Market cihazı kalıcı olarak seller_$sellerId bildirimlerine bağlandı.");
      return true;
    } catch (e) {
      debugPrint("Abonelik hatası: $e");
      return false;
    }
  }

  // --- ESNAF BİLDİRİMİNİ KALICI OLARAK KAPAT ---
  Future<void> unsubscribeAsSeller(String sellerId, {String? marketId}) async {
    try {
      await _safeUnsubscribeTopic("seller_$sellerId");

      await FirebaseFirestore.instance.collection('sellers').doc(sellerId).set({
        'sellerNotificationEnabled': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (marketId != null && marketId.isNotEmpty) {
        try {
          await FirebaseFirestore.instance
              .collection('markets')
              .doc(marketId)
              .set({
            'sellerNotificationEnabled': false,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }

      debugPrint("🛑 Esnaf cihazı seller_$sellerId konusundan ayrıldı.");
    } catch (e) {
      debugPrint("Abonelikten çıkma hatası: $e");
    }
  }

  // --- DEPREM BİLDİRİM ABONELİĞİ ---
  Future<void> subscribeEarthquakeAlerts() async {
    try {
      await FirebaseMessaging.instance.subscribeToTopic('earthquake_alerts');
      debugPrint('🌍 Deprem bildirimlerine abone olundu.');
    } catch (e) {
      debugPrint('Deprem abonelik hatası: $e');
    }
  }

  Future<void> unsubscribeEarthquakeAlerts() async {
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic('earthquake_alerts');
      debugPrint('🔕 Deprem bildirimlerinden çıkıldı.');
    } catch (e) {
      debugPrint('Deprem abonelik çıkma hatası: $e');
    }
  }

  // --- NAMAZ VAKTİ BİLDİRİMİ ---
  Future<void> showNamazAlert(String vakitAdi) async {
    NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: AndroidNotificationDetails(
        namazChannel.id,
        namazChannel.name,
        channelDescription: namazChannel.description,
        importance: Importance.max,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
        color: const Color(0xFF0056D2),
        playSound: true,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
        presentBadge: true,
      ),
    );

    await _localNotifications.show(
      999,
      "🕌 Ezan Vakti: $vakitAdi",
      "Pazarcık için $vakitAdi vakti geldi. Rabbim kabul etsin.",
      platformChannelSpecifics,
      payload: jsonEncode({'type': 'namaz', 'vakit': vakitAdi}),
    );
  }

  Future<void> schedulePrayerAlerts(Map<String, String> prayerTimes) async {
    if (kIsWeb) return;

    await cancelPrayerAlerts();
    final entries = prayerTimes.entries
        .where((entry) => entry.key != 'Güneş')
        .toList(growable: false);

    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(entry.value);
      if (match == null) continue;

      final hour = int.parse(match.group(1)!);
      final minute = int.parse(match.group(2)!);
      final now = tz.TZDateTime.now(tz.local);
      var scheduled =
          tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      if (!scheduled.isAfter(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      await _localNotifications.zonedSchedule(
        7100 + index,
        'Ezan Vakti: ${entry.key}',
        'Pazarcık için ${entry.key} vakti geldi.',
        scheduled,
        NotificationDetails(
          android: AndroidNotificationDetails(
            namazChannel.id,
            namazChannel.name,
            channelDescription: namazChannel.description,
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            icon: '@mipmap/ic_launcher',
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: jsonEncode({'type': 'namaz', 'vakit': entry.key}),
      );
    }
  }

  Future<void> cancelPrayerAlerts() async {
    if (kIsWeb) return;
    for (var index = 0; index < 6; index++) {
      await _localNotifications.cancel(7100 + index);
    }
  }

  Future<String> _downloadAndSaveFile(String url, String fileName) async {
    final Directory directory = await getApplicationDocumentsDirectory();
    final String filePath = '${directory.path}/$fileName';
    final response = await http.get(Uri.parse(url));
    await File(filePath).writeAsBytes(response.bodyBytes);
    return filePath;
  }

  void showSimpleDetail(String title, String body) {
    if (navigatorKey?.currentContext == null) return;
    showCupertinoDialog(
      context: navigatorKey!.currentContext!,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          CupertinoDialogAction(
              child: const Text("Tamam"),
              onPressed: () => Navigator.pop(context))
        ],
      ),
    );
  }
}
