import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pazarcik_portal/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulama girişinde ve ana ekranda bildirim izni kapalı olan kullanıcılara:
/// 1) İlk girişte tek seferlik (veya 2 gün ertelemeli) iPhone tarzı şık "Bildirimleri Aktif Et" penceresi gösterir.
/// 2) İzin hâlâ kapalıysa ana ekranda kompakt bir "Bildirimler Kapalı -> Aktif Et" şeridi gösterir.
class NotificationPermissionPromptSheet extends StatefulWidget {
  const NotificationPermissionPromptSheet({super.key});

  static bool _dialogShownThisSession = false;

  /// Giriş sonrası çağrılır; izin kapalıysa ve kullanıcı yakın zamanda "Şimdilik Geç" demediyse modal açar.
  static Future<void> maybeShowOnEntry(BuildContext context) async {
    if (_dialogShownThisSession) return;

    final granted = await NotificationService().refreshPermissionAndSyncToken();
    if (granted) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final snoozedUntil = prefs.getInt('notif_prompt_snoozed_until_ms') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch < snoozedUntil) {
        return;
      }
    } catch (_) {}

    if (!context.mounted) return;
    _dialogShownThisSession = true;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NotificationPermissionPromptSheet(),
    );
  }

  /// Banner veya ayarlar üzerinden doğrudan açmak için (snooze kontrolü yapmaz).
  static Future<bool> showDirect(BuildContext context) async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NotificationPermissionPromptSheet(),
    );
    return res == true;
  }

  @override
  State<NotificationPermissionPromptSheet> createState() =>
      _NotificationPermissionPromptSheetState();
}

class _NotificationPermissionPromptSheetState
    extends State<NotificationPermissionPromptSheet> {
  bool _loading = false;

  Future<void> _activate() async {
    if (_loading) return;
    setState(() => _loading = true);

    final granted = await NotificationService().requestAndActivateNotifications(
      openSettingsIfPermanentlyDenied: true,
    );

    if (!mounted) return;
    setState(() => _loading = false);

    if (granted) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('notif_prompt_snoozed_until_ms');
      } catch (_) {}
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
              '🔔 Bildirimler aktif edildi! Artık hiçbir duyuru ve siparişi kaçırmayacaksınız.'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      // Web veya mobilde tarayıcı/sistem ayarı kilitliyse kullanıcıya net yol göster
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb
                ? 'Tarayıcı adres çubuğundaki kilit (🔒) simgesinden Bildirimler iznini "İzin Ver" yapınız.'
                : 'Cihaz Ayarları > Pazarcık Portal > Bildirimler bölümünden izni açabilirsiniz.',
          ),
          backgroundColor: const Color(0xFFF59E0B),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _snooze() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        'notif_prompt_snoozed_until_ms',
        DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch,
      );
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF161D2A) : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? Colors.white70 : const Color(0xFF475569);

    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: EdgeInsets.fromLTRB(
              22,
              14,
              22,
              MediaQuery.of(context).padding.bottom + 20,
            ),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.22),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2563EB), Color(0xFF3B82F6)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2563EB).withOpacity(0.32),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Icon(
                    CupertinoIcons.bell_fill,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Bildirimleri Aktif Edin',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Pazarcık\'taki acil duyuruları, yemek & market sipariş durumunuzu ve önemli fırsatları kaçırmamak için bildirimlere izin verin.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: subColor,
                  ),
                ),
                const SizedBox(height: 18),
                _benefitRow(
                  icon: CupertinoIcons.cube_box_fill,
                  color: const Color(0xFF10B981),
                  text: 'Siparişiniz onaylandığında ve kurye kapıya geldiğinde anında uyarı',
                  isDark: isDark,
                ),
                const SizedBox(height: 10),
                _benefitRow(
                  icon: CupertinoIcons.speaker_2_fill,
                  color: const Color(0xFFF59E0B),
                  text: 'Belediye, vefat, kesinti ve acil Pazarcık duyuruları',
                  isDark: isDark,
                ),
                const SizedBox(height: 10),
                _benefitRow(
                  icon: CupertinoIcons.tag_fill,
                  color: const Color(0xFF8B5CF6),
                  text: 'Esnaf indirimleri, iş ilanları ve Çek-Gönder yanıtları',
                  isDark: isDark,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _loading ? null : _activate,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: _loading
                        ? const SizedBox.shrink()
                        : const Icon(CupertinoIcons.bell_fill, size: 19),
                    label: _loading
                        ? const CupertinoActivityIndicator(color: Colors.white)
                        : const Text(
                            'Bildirimleri Şimdi Aç',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: _loading ? null : _snooze,
                  child: Text(
                    'Daha Sonra Hatırlat',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white54 : Colors.black45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _benefitRow({
    required IconData icon,
    required Color color,
    required String text,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withOpacity(0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF1E293B),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ana sayfa üstünde yalnızca bildirim izni kapalıysa görünen zarif hatırlatma kartı.
class HomeNotificationPermissionBanner extends StatefulWidget {
  final bool isDark;
  const HomeNotificationPermissionBanner({super.key, required this.isDark});

  @override
  State<HomeNotificationPermissionBanner> createState() =>
      _HomeNotificationPermissionBannerState();
}

class _HomeNotificationPermissionBannerState
    extends State<HomeNotificationPermissionBanner>
    with WidgetsBindingObserver {
  bool _dismissedForSession = false;
  bool _activating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService().refreshPermissionStatusOnly();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Kullanıcı telefon ayarlarından izni açıp döndüğünde şerit anında kaybolur ve token kaydedilir!
      NotificationService().refreshPermissionAndSyncToken();
    }
  }

  Future<void> _handleActivateTap() async {
    if (_activating) return;
    setState(() => _activating = true);
    final granted = await NotificationService().requestAndActivateNotifications(
      openSettingsIfPermanentlyDenied: true,
    );
    if (!mounted) return;
    setState(() => _activating = false);
    if (granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('🔔 Bildirimler başarıyla açıldı!'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    } else {
      await NotificationPermissionPromptSheet.showDirect(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissedForSession) return const SizedBox.shrink();

    return ValueListenableBuilder<bool>(
      valueListenable: NotificationService().permissionGrantedNotifier,
      builder: (context, granted, _) {
        if (granted) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: widget.isDark
                  ? [const Color(0xFF1E293B), const Color(0xFF0F172A)]
                  : [const Color(0xFFEFF6FF), const Color(0xFFDBEAFE)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF3B82F6).withOpacity(0.35),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.bell_slash_fill,
                  color: Color(0xFF2563EB),
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bildirimleriniz Kapalı',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: widget.isDark
                            ? Colors.white
                            : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sipariş ve ilçe duyurularını kaçırmamak için aktif edin.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: widget.isDark
                            ? Colors.white70
                            : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _activating ? null : _handleActivateTap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: _activating
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CupertinoActivityIndicator(
                            color: Colors.white, radius: 7),
                      )
                    : const Text(
                        'Aktif Et',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => setState(() => _dismissedForSession = true),
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 14,
                    color: widget.isDark ? Colors.white54 : Colors.black45,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
