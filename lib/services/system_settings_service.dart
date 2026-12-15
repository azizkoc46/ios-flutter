import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Admin paneli üzerinden yönetilen genel güvenlik ve sistem ayarları servisi.
class SystemSettingsService extends ChangeNotifier {
  static final SystemSettingsService instance = SystemSettingsService._internal();

  SystemSettingsService._internal();

  bool _requirePhoneVerification = false;
  bool _blockAnonymousUsers = false;
  bool _initialized = false;
  StreamSubscription<DocumentSnapshot>? _subscription;

  // Oturum içinde doğrulaması tamamlanan kullanıcıları anında belleğe kaydeder.
  // Böylece Firestore gecikmesi veya token yenilenme gecikmesi yüzünden kullanıcı
  // ASLA tekrar telefon doğrulama ekranına düşmez!
  final Set<String> _sessionVerifiedUids = <String>{};
  final Map<String, String> _sessionVerifiedPhones = <String, String>{};

  bool get requirePhoneVerification => _requirePhoneVerification;
  bool get blockAnonymousUsers => _blockAnonymousUsers;
  bool get isInitialized => _initialized;

  /// Telefon doğrulaması tamamlandığı an çağrılır ve tüm kapıları (SecurityGateWrapper vb.) anında açar.
  void markPhoneVerifiedLocally(String uid, [String? phone]) {
    if (uid.trim().isEmpty) return;
    _sessionVerifiedUids.add(uid.trim());
    if (phone != null && phone.trim().isNotEmpty) {
      _sessionVerifiedPhones[uid.trim()] = phone.trim();
    }
    notifyListeners();
  }

  String? getLocallyVerifiedPhone(String uid) => _sessionVerifiedPhones[uid];

  /// Servisi başlatır ve gerçek zamanlı olarak ayar değişikliklerini dinler.
  void init() {
    if (_initialized) return;
    _initialized = true;

    try {
      _subscription = FirebaseFirestore.instance
          .collection('app_settings')
          .doc('general')
          .snapshots()
          .listen(
        (doc) {
          if (doc.exists) {
            final data = doc.data();
            _requirePhoneVerification =
                data?['requirePhoneVerification'] == true;
            _blockAnonymousUsers = data?['blockAnonymousUsers'] == true;
            notifyListeners();
          }
        },
        onError: (e) {
          debugPrint('SystemSettingsService dinleme hatası: $e');
        },
      );
    } catch (e) {
      debugPrint('SystemSettingsService init hatası: $e');
    }
  }

  /// Belirli bir kullanıcının telefonunun doğrulanıp doğrulanmadığını kontrol eder.
  Future<bool> isUserPhoneVerified([User? user]) async {
    final initialUser = user ?? FirebaseAuth.instance.currentUser;
    if (initialUser == null || initialUser.isAnonymous) return false;
    User activeUser = initialUser;

    // 0. Bu oturumda zaten doğrulandıysa hiç bekletmeden true döndür!
    if (_sessionVerifiedUids.contains(activeUser.uid)) {
      return true;
    }

    // 1. Firebase Auth üzerinde doğrudan doğrulanmış telefon veya phone provider varsa
    if ((activeUser.phoneNumber != null &&
            activeUser.phoneNumber!.trim().isNotEmpty) ||
        activeUser.providerData.any((p) =>
            p.providerId == 'phone' &&
            (p.phoneNumber ?? '').trim().isNotEmpty)) {
      _sessionVerifiedUids.add(activeUser.uid);
      return true;
    }

    // 2. Android SIM otomatik eşleşme (verificationCompleted) sonrası currentUser bellekte eski kalmış olabilir -> reload dene
    try {
      await activeUser.reload();
      activeUser = FirebaseAuth.instance.currentUser ?? activeUser;
      if ((activeUser.phoneNumber != null &&
              activeUser.phoneNumber!.trim().isNotEmpty) ||
          activeUser.providerData.any((p) => p.providerId == 'phone')) {
        _sessionVerifiedUids.add(activeUser.uid);
        return true;
      }
    } catch (_) {}

    try {
      // 3. Önce sunucudan (cache atlayarak) customers koleksiyonuna bak, çevrimdışıysa normal oku
      DocumentSnapshot<Map<String, dynamic>> custDoc;
      try {
        custDoc = await FirebaseFirestore.instance
            .collection('customers')
            .doc(activeUser.uid)
            .get(const GetOptions(source: Source.serverAndCache));
      } catch (_) {
        custDoc = await FirebaseFirestore.instance
            .collection('customers')
            .doc(activeUser.uid)
            .get();
      }

      if (custDoc.exists &&
          (custDoc.data()?['phoneVerified'] == true ||
              custDoc.data()?['isPhoneVerified'] == true)) {
        _sessionVerifiedUids.add(activeUser.uid);
        return true;
      }

      // 4. users koleksiyonuna da bak (yedek)
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(activeUser.uid)
          .get();

      if (userDoc.exists &&
          (userDoc.data()?['phoneVerified'] == true ||
              userDoc.data()?['isPhoneVerified'] == true)) {
        _sessionVerifiedUids.add(activeUser.uid);
        return true;
      }
    } catch (e) {
      debugPrint('Telefon doğrulama durumu kontrol hatası: $e');
    }

    return false;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
