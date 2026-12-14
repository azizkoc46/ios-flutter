import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/notification_service.dart';
import '../services/order_sound_alert.dart';

/// Market & Yemek Esnaf Panelleri için kompakt Apple iOS AppBar Zil Kontrolü:
/// - Üstte yer kaplayan kalıcı çubuk YOKTUR!
/// - YALNIZCA ilk girişte (SharedPreferences ile 1 kez) sesli bildirim açma pop-up'ı gösterir, sonra bir daha rahatsız etmez.
/// - Sağ üstte her zaman erişilebilen şık Zil (🔔/🔕) butonu ile istendiği zaman tek dokunuşla aç/kapat & ses testi yapılır.
/// - Arka planda yeni "Onay Bekliyor" siparişlerini canlı izler ve yeni sipariş geldiğinde yüksek zil sesi + canlı uyarı kartı açar.
class SellerNotificationAppBarBell extends StatefulWidget {
  final String sellerUid;
  final String? marketId;
  final VoidCallback? onOpenOrdersTap;

  const SellerNotificationAppBarBell({
    super.key,
    required this.sellerUid,
    this.marketId,
    this.onOpenOrdersTap,
  });

  @override
  State<SellerNotificationAppBarBell> createState() =>
      _SellerNotificationAppBarBellState();
}

class _SellerNotificationAppBarBellState
    extends State<SellerNotificationAppBarBell> {
  bool _enabled = false;
  bool _busy = false;
  StreamSubscription<QuerySnapshot>? _ordersSub;
  final Set<String> _knownOrderIds = {};
  bool _ordersInitialized = false;

  String get _promptKey =>
      'seller_notif_first_prompt_${widget.marketId ?? widget.sellerUid}';

  @override
  void initState() {
    super.initState();
    _initNotificationState();
    _startIncomingOrderWatcher();
  }

  @override
  void dispose() {
    _ordersSub?.cancel();
    super.dispose();
  }

  Future<void> _initNotificationState() async {
    if (widget.sellerUid.isEmpty) return;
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

    if (enabled) {
      // Aktifse WebAudio'yu sessizce hazırla
      OrderSoundAlert.unlockAudio();
    }

    if (!mounted) return;
    setState(() => _enabled = enabled);

    // SADECE İLK GİRİŞTE 1 KEZ SOR, SONRA KAYBOLSUN!
    if (!enabled) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final alreadyPrompted = prefs.getBool(_promptKey) ?? false;
        if (!alreadyPrompted && mounted) {
          await prefs.setBool(_promptKey, true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_enabled) _showFirstEntryPopup();
          });
        }
      } catch (_) {}
    }
  }

  void _showFirstEntryPopup() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF34C759), Color(0xFF007AFF)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(CupertinoIcons.bell_fill,
                    color: Colors.white, size: 30),
              ),
              const SizedBox(height: 16),
              Text(
                'Sipariş Bildirimlerini Açın',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: const Color(0xFF1C1C1E),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Yeni sipariş geldiğinde zil sesiyle anında haberdar olmak için bildirimleri açabilirsiniz. İstediğiniz zaman sağ üstteki zil ikonundan açıp kapatabilirsiniz.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13, color: Colors.black54, height: 1.45),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _setEnabled(true);
                  },
                  icon: const Icon(CupertinoIcons.volume_up, size: 19),
                  label: const Text('Bildirimleri & Sesi Aç',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF34C759),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15)),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Sonra',
                    style: TextStyle(
                        color: Colors.black45, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setEnabled(bool next) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (next) {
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
              content: const Text('🔔 Sesli sipariş bildirimleri açıldı!'),
              backgroundColor: const Color(0xFF34C759),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Bildirim izni tarayıcı/cihaz ayarlarından kapalı. Lütfen izin verin.'),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        await NotificationService().unsubscribeAsSeller(
          widget.sellerUid,
          marketId: widget.marketId,
        );
        if (!mounted) return;
        setState(() => _enabled = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('🔕 Sipariş bildirimleri kapatıldı.'),
            backgroundColor: Colors.blueGrey,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openBellControlSheet() {
    OrderSoundAlert.unlockAudio();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (_enabled
                              ? const Color(0xFF34C759)
                              : Colors.grey)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      _enabled
                          ? CupertinoIcons.bell_fill
                          : CupertinoIcons.bell_slash_fill,
                      color: _enabled ? const Color(0xFF34C759) : Colors.grey,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sesli Sipariş Bildirimleri',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          _enabled
                              ? 'Aktif • Yeni siparişlerde zil çalar'
                              : 'Kapalı • Açmak için anahtarı kaydırın',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  CupertinoSwitch(
                    value: _enabled,
                    activeTrackColor: const Color(0xFF34C759),
                    onChanged: (v) async {
                      await _setEnabled(v);
                      if (ctx.mounted) setMState(() {});
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: () {
                    OrderSoundAlert.unlockAudio();
                    OrderSoundAlert.playNewOrderBell();
                    NotificationService().showOrderAlertLocal(
                      title: '🔔 Test Sipariş Zili',
                      body:
                          'Yeni sipariş geldiğinde bu şekilde sesli uyarı alacaksınız.',
                      isSellerOrder: true,
                    );
                  },
                  icon: const Icon(CupertinoIcons.volume_up, size: 18),
                  label: const Text('Zil Sesini Test Et',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF007AFF),
                    side: const BorderSide(color: Color(0xFF007AFF)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
        return isMarketPanel ? t == 'market' : t != 'market';
      }).toList();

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
        if (!_enabled) continue;

        final customer = (data['customerName'] ?? 'Müşteri').toString();
        final amount = (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final hood = (data['neighborhood'] ?? '').toString();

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
          showDialog(
            context: context,
            builder: (ctx) => Dialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26)),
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
                          color: Color(0xFFFF6B00), size: 34),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isMarketPanel
                          ? '🛒 YENİ MARKET SİPARİŞİ!'
                          : '🍽️ YENİ SİPARİŞ GELDİ!',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w900, fontSize: 16.5),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$customer${hood.isNotEmpty ? '\n$hood' : ''}\nTutar: ₺${amount.toStringAsFixed(2)}',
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
                            style: TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
      }
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _openBellControlSheet,
      child: Tooltip(
        message: _enabled
            ? 'Sesli Bildirimler Açık (Ayarlar için dokunun)'
            : 'Bildirimler Kapalı (Açmak için dokunun)',
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: _enabled
                ? const Color(0xFF34C759).withValues(alpha: 0.14)
                : const Color(0xFF8E8E93).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _enabled
                    ? CupertinoIcons.bell_fill
                    : CupertinoIcons.bell_slash_fill,
                size: 17,
                color: _enabled
                    ? const Color(0xFF16A34A)
                    : const Color(0xFF6E6E73),
              ),
              const SizedBox(width: 4),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _enabled
                      ? const Color(0xFF34C759)
                      : const Color(0xFFFF3B30),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
