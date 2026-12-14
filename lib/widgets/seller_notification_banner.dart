import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/notification_service.dart';
import '../services/order_sound_alert.dart';

/// Market & Yemek Esnaf Panelleri için ortak:
/// 1) Üstte "Bildirimleri Aç / Sesli Uyarı Aktif" şık Apple iOS banner'ı + Sesi Test Et tuşu
/// 2) Panel aktif edilip girildiğinde bildirimler/ses kapalıysa otomatik açılan Pop-Up uyarısı
/// 3) Canlı sipariş dinleyicisi: Yeni "Onay Bekliyor" siparişi geldiği anda yüksek zil sesi + canlı pop-up kartı!
class SellerNotificationBanner extends StatefulWidget {
  final String sellerUid;
  final String? marketId; // Market panelindeyse dolu, yemek panelindeyse null
  final VoidCallback? onOpenOrdersTap;

  const SellerNotificationBanner({
    super.key,
    required this.sellerUid,
    this.marketId,
    this.onOpenOrdersTap,
  });

  @override
  State<SellerNotificationBanner> createState() =>
      _SellerNotificationBannerState();
}

class _SellerNotificationBannerState extends State<SellerNotificationBanner> {
  bool _loading = true;
  bool _enabled = false;
  bool _activating = false;
  bool _popupShown = false;

  StreamSubscription<QuerySnapshot>? _ordersSub;
  final Set<String> _knownOrderIds = {};
  bool _ordersInitialized = false;
  int _pendingCount = 0;

  @override
  void initState() {
    super.initState();
    _loadStatus();
    _startIncomingOrderWatcher();
  }

  @override
  void dispose() {
    _ordersSub?.cancel();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    if (widget.sellerUid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    bool enabled = false;
    try {
      if (widget.marketId != null && widget.marketId!.isNotEmpty) {
        final mDoc = await FirebaseFirestore.instance
            .collection('markets')
            .doc(widget.marketId)
            .get();
        if (mDoc.exists && mDoc.data()?['sellerNotificationEnabled'] == true) {
          enabled = true;
        }
      }
      if (!enabled) {
        final sDoc = await FirebaseFirestore.instance
            .collection('sellers')
            .doc(widget.sellerUid)
            .get();
        if (sDoc.exists && sDoc.data()?['sellerNotificationEnabled'] == true) {
          enabled = true;
        }
      }
    } catch (_) {}

    // Web'de tarayıcı bildirimi veya ses kilidi henüz açılmadıysa tekrar uyar
    final needsWebUnlock = kIsWeb &&
        (!OrderSoundAlert.isSessionAudioUnlocked ||
            OrderSoundAlert.getBrowserNotificationPermission() != 'granted');

    if (!mounted) return;
    setState(() {
      _enabled = enabled && !needsWebUnlock;
      _loading = false;
    });

    if (!_enabled) {
      _showEnablePopupOnce();
    }
  }

  void _showEnablePopupOnce() {
    if (_popupShown || !mounted) return;
    _popupShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _enabled) return;
      showDialog(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF6B00), Color(0xFFFF2D55)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF6B00).withValues(alpha: 0.3),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(CupertinoIcons.bell_fill,
                      color: Colors.white, size: 32),
                ),
                const SizedBox(height: 16),
                Text(
                  'Gelen Siparişleri Sesli Alın!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: const Color(0xFF1C1C1E),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.marketId != null
                      ? 'Yeni market siparişi geldiği anda zil sesiyle uyarı almak ve siparişleri kaçırmamak için sesli bildirimleri hemen açın.'
                      : 'Yeni yemek siparişi geldiği anda zil sesiyle uyarı almak ve siparişleri kaçırmamak için sesli bildirimleri hemen açın.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Colors.black54,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _activateNotifications();
                    },
                    icon: const Icon(CupertinoIcons.volume_up, size: 19),
                    label: const Text(
                      'Bildirimleri & Zil Sesini Aç',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF34C759),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Şimdilik Atla',
                    style: TextStyle(
                        color: Colors.black45, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Future<void> _activateNotifications() async {
    if (_activating) return;
    setState(() => _activating = true);
    try {
      OrderSoundAlert.unlockAudio();
      final ok = await NotificationService().subscribeAsSeller(
        widget.sellerUid,
        marketId: widget.marketId,
      );
      if (!mounted) return;
      if (ok) {
        OrderSoundAlert.playNewOrderBell();
        setState(() => _enabled = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
                '🔔 Sesli sipariş bildirimleri açıldı! Yeni sipariş geldiğinde zil çalacaktır.'),
            backgroundColor: const Color(0xFF34C759),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Bildirim izni tarayıcı/telefon ayarlarından kapalı. Lütfen izin verin.'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _activating = false);
    }
  }

  void _testBell() {
    OrderSoundAlert.unlockAudio();
    OrderSoundAlert.playNewOrderBell();
    NotificationService().showOrderAlertLocal(
      title: '🔔 Test Sipariş Zili Çalışıyor!',
      body: 'Yeni sipariş geldiğinde bu şekilde sesli uyarı alacaksınız.',
      isSellerOrder: true,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('🔊 Sipariş zil sesi test edildi!'),
          backgroundColor: const Color(0xFF007AFF),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
    }
  }

  void _startIncomingOrderWatcher() {
    if (widget.sellerUid.isEmpty) return;
    _ordersSub = FirebaseFirestore.instance
        .collection('orders')
        .where('sellerId', isEqualTo: widget.sellerUid)
        .limit(40)
        .snapshots()
        .listen((snap) {
      final isMarketPanel = widget.marketId != null;
      final relevantDocs = snap.docs.where((d) {
        final t = (d.data()['orderType'] ?? '').toString();
        if (isMarketPanel) return t == 'market';
        return t != 'market';
      }).toList();

      final pending = relevantDocs
          .where((d) => (d.data()['status'] ?? '') == 'Onay Bekliyor')
          .length;
      if (mounted && pending != _pendingCount) {
        setState(() => _pendingCount = pending);
      }

      if (!_ordersInitialized) {
        for (final d in relevantDocs) {
          _knownOrderIds.add(d.id);
        }
        _ordersInitialized = true;
        return;
      }

      for (final doc in relevantDocs) {
        if (_knownOrderIds.contains(doc.id)) continue;
        _knownOrderIds.add(doc.id);
        final data = doc.data();
        if ((data['status'] ?? '') != 'Onay Bekliyor') continue;

        final customer = (data['customerName'] ?? 'Müşteri').toString();
        final amount = (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final hood = (data['neighborhood'] ?? '').toString();

        // Yüksek sesli sipariş zilini çal!
        OrderSoundAlert.playNewOrderBell();
        NotificationService().showOrderAlertLocal(
          title: isMarketPanel
              ? '🛒 YENİ MARKET SİPARİŞİ!'
              : '🍽️ YENİ YEMEK SİPARİŞİ!',
          body:
              '$customer${hood.isNotEmpty ? ' ($hood)' : ''} • ₺${amount.toStringAsFixed(2)}',
          isSellerOrder: true,
        );

        if (mounted) {
          _showLiveIncomingOrderPopup(
            customer: customer,
            amount: amount,
            neighborhood: hood,
            isMarket: isMarketPanel,
          );
        }
      }
    }, onError: (_) {});
  }

  void _showLiveIncomingOrderPopup({
    required String customer,
    required double amount,
    required String neighborhood,
    required bool isMarket,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF6B00).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(CupertinoIcons.bell_fill,
                    color: Color(0xFFFF6B00), size: 36),
              ),
              const SizedBox(height: 12),
              Text(
                isMarket
                    ? '🛒 YENİ MARKET SİPARİŞİ GELDİ!'
                    : '🍽️ YENİ SİPARİŞ GELDİ!',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900, fontSize: 16.5),
              ),
              const SizedBox(height: 8),
              Text(
                '$customer${neighborhood.isNotEmpty ? '\n$neighborhood' : ''}\nTutar: ₺${amount.toStringAsFixed(2)}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                    height: 1.4),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    widget.onOpenOrdersTap?.call();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF34C759),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Siparişi Gör & Onayla',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    if (_enabled) {
      return Container(
        margin: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          children: [
            const Icon(CupertinoIcons.checkmark_seal_fill,
                color: Color(0xFF059669), size: 20),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sesli Sipariş Bildirimleri Aktif 🔔',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFF065F46),
                    ),
                  ),
                  Text(
                    _pendingCount > 0
                        ? '$_pendingCount adet onay bekleyen yeni sipariş var!'
                        : 'Yeni sipariş geldiğinde otomatik zil çalacak',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF047857),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: _testBell,
              icon: const Icon(CupertinoIcons.volume_up, size: 15),
              label: const Text('Test Et',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF065F46),
                backgroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFDC2626), Color(0xFFFF6B00)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFDC2626).withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(CupertinoIcons.bell_slash_fill,
                color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sipariş Bildirimleri Kapalı!',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                const Text(
                  'Gelen siparişleri anında sesli görmek için açın',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: _activating ? null : _activateNotifications,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFDC2626),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _activating
                ? const CupertinoActivityIndicator(radius: 8)
                : const Text('Bildirimleri Aç',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
